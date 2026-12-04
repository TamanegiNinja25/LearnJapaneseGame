extends ScreenBase
## 辞書: searchable word list (unlocked stages, filter by level) and the entry card (concept §5).
## Opening an entry discovers the word; 学習する adds it to reviews within the daily budget.
## Besides typing, a word can be searched by handwriting a character (書いて探す, ranked by
## KanjiRecognizer), by building a kanji from its components (部品で探す) or by speaking
## (話して探す, Android speech recognition).

var _list: ItemList
var _entry_box: VBoxContainer
var _results: Array[Dictionary] = []
var _level := ""   # "" = all unlocked stages
var _query := ""
var _search: LineEdit
var _pad: WritingPad
var _candidates: HFlowContainer
var _picked_parts: Array = []


func _ready() -> void:
	var root := UITheme.hbox(UITheme.GAP_SECTION)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 32
	root.offset_right = -32
	root.offset_top = 24
	root.offset_bottom = -24
	add_child(root)

	var left := UITheme.vbox(12)
	left.custom_minimum_size.x = 420 if Progress.show_english() else 340
	root.add_child(left)
	left.add_child(UITheme.ja("{辞書|じしょ}", UITheme.SIZE_H1))
	var search := LineEdit.new()
	_search = search
	search.placeholder_text = "さがす / search (romaji ok)"
	search.text = String(args.get("query", ""))
	_query = search.text
	search.text_changed.connect(func(t: String) -> void:
		_query = t
		_refresh_list())
	left.add_child(search)
	var tools := HFlowContainer.new()
	tools.add_theme_constant_override("h_separation", 8)
	tools.add_theme_constant_override("v_separation", 8)
	left.add_child(tools)
	# Short labels keep the three tools on one row, leaving room for the word list on phones.
	var write := UITheme.button("✎ 書く", false)
	write.pressed.connect(_show_handwriting)
	tools.add_child(write)
	var parts := UITheme.button("部品", false)
	parts.pressed.connect(_show_parts)
	tools.add_child(parts)
	if SpeechInput.available():
		var mic := MicButton.new("● 話す")
		mic.heard.connect(func(heard: Array[String]) -> void: _set_query(heard[0]))
		tools.add_child(mic)
	var levels := OptionButton.new()
	levels.add_item("すべて")
	var unlocked: Array[StringName] = []
	for s: StringName in Mastery.STAGES:
		if not ContentDB.stage_items("vocab", s).is_empty():
			unlocked.append(s)
		if s == Progress.stage:
			break
	for s in unlocked:
		levels.add_item(String(s))
	levels.item_selected.connect(func(i: int) -> void:
		_level = "" if i == 0 else levels.get_item_text(i)
		_refresh_list())
	var filter_row := UITheme.hbox(12)
	left.add_child(filter_row)
	levels.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	filter_row.add_child(levels)
	var budget := UITheme.ja("{新語|しんご}：%d" % Progress.budget_left(), UITheme.SIZE_CAPTION, UITheme.TEXT_SECONDARY)
	budget.autowrap = false
	budget.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	budget.tooltip_text = "New words you can still study today"
	filter_row.add_child(budget)
	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_selected.connect(_on_selected)
	if DisplayServer.is_touchscreen_available():
		_touch_list(_list)
	else:
		ScreenBase.touch_scroll_list(_list)
	left.add_child(_list)

	var scroll := ScreenBase.make_scroll(root)
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_entry_box = UITheme.vbox(UITheme.GAP)
	_entry_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_entry_box)

	_refresh_list()
	var start := 0
	if args.has("word_id"):
		for i in _results.size():
			if _results[i]["id"] == args["word_id"]:
				start = i
	elif not _results.is_empty():
		# Prefer the first word not yet studied (今日の単語).
		for i in _results.size():
			if not Progress.in_srs(_results[i]["id"]):
				start = i
				break
	if not _results.is_empty():
		_list.select(start)
		_list.ensure_current_is_visible()
		_on_selected(start)
	_list.call_deferred("grab_focus")


## Touch: a swipe scrolls the list; only a tap (little movement) opens the word under the finger.
func _touch_list(list: ItemList) -> void:
	var state := {"down": Vector2.ZERO, "moved": 0.0}
	list.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventScreenDrag:
			list.get_v_scroll_bar().value -= (e as InputEventScreenDrag).relative.y
			state["moved"] = float(state["moved"]) + (e as InputEventScreenDrag).relative.length()
			list.accept_event()
		elif e is InputEventMouseButton and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			var mb := e as InputEventMouseButton
			if mb.pressed:
				state["down"] = mb.position
				state["moved"] = 0.0
			elif float(state["moved"]) < 20.0:
				var idx := list.get_item_at_position(mb.position, true)
				if idx >= 0:
					list.select(idx)
					_on_selected(idx)
			list.accept_event())


func _pool() -> Array:
	var pool := ContentDB.unlocked_items("vocab", Progress.stage)
	if _level != "":
		pool = pool.filter(func(e: Dictionary) -> bool: return e["level"] == _level)
	return pool


func _refresh_list() -> void:
	var pool := _pool()
	_results = ContentDB.search_vocab(_query, pool) if not pool.is_empty() else []
	_list.clear()
	for e in _results:
		var rank := Progress.rank_of(e["id"])
		var marker := "●" if rank >= Mastery.Rank.LEARNED else ("◐" if Progress.in_srs(e["id"]) else ("・" if rank > Mastery.Rank.UNSEEN else "○"))
		var rd: String = "　" + e["reading"] if e["headword"] != e["reading"] else ""
		var gloss := "  — " + ExamBuilder._short_gloss(e["english"]) if Progress.show_english() else ""
		_list.add_item("%s %s%s%s" % [marker, e["headword"], rd, gloss])


func _set_query(text: String) -> void:
	_search.text = text
	_query = text
	_search.caret_column = text.length()
	_refresh_list()
	if not _results.is_empty():
		_list.select(0)


## Add a found character to the search box (handwriting and component search).
func _append_char(ch: String) -> void:
	_set_query(_search.text + ch)


func _tool_card(markup: String, english: String) -> VBoxContainer:
	ScreenBase.clear(_entry_box)
	var card := UITheme.card()
	_entry_box.add_child(card)
	var v := UITheme.vbox(12)
	card.add_child(v)
	v.add_child(ScreenBase.ja_en(markup, english, UITheme.SIZE_H2))
	return v


func _char_button(ch: String) -> Button:
	var b := Button.new()
	b.text = ch
	b.custom_minimum_size = Vector2(64, 64)
	b.add_theme_font_override("font", UITheme.font(500))
	b.add_theme_font_size_override("font_size", 32)
	UITheme.set_tile(b)
	b.pressed.connect(_append_char.bind(ch))
	return b


# ---------------------------------------------------------------- 書いて探す

func _show_handwriting() -> void:
	var v := _tool_card("{書|か}いて{探|さが}す", "Write a character to search")
	if Progress.show_explanations():
		v.add_child(UITheme.en("Write one character in stroke order, then tap the match to add it to the search. Repeat for the next character.", UITheme.SIZE_LABEL))
	var row := UITheme.hbox(UITheme.GAP)
	v.add_child(row)
	_pad = WritingPad.new()
	_pad.free_mode = true
	_pad.custom_minimum_size = Vector2(300, 300)
	_pad.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_pad.stroke_drawn.connect(func(_p: PackedVector2Array) -> void: _update_candidates())
	row.add_child(_pad)
	var side := UITheme.vbox(8)
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(side)
	_candidates = HFlowContainer.new()
	_candidates.add_theme_constant_override("h_separation", 8)
	_candidates.add_theme_constant_override("v_separation", 8)
	side.add_child(_candidates)
	var buttons := HFlowContainer.new()
	buttons.add_theme_constant_override("h_separation", 8)
	side.add_child(buttons)
	var undo := UITheme.button("戻す", false)
	undo.pressed.connect(func() -> void:
		_pad.undo_free()
		_update_candidates())
	buttons.add_child(undo)
	var clear := UITheme.button("消す", false)
	clear.pressed.connect(func() -> void:
		_pad.clear_free()
		_update_candidates())
	buttons.add_child(clear)
	_update_candidates()


func _update_candidates() -> void:
	ScreenBase.clear(_candidates)
	if _pad.free_strokes.is_empty():
		_candidates.add_child(UITheme.ja("{字|じ}を１つ{書|か}いてください。", UITheme.SIZE_LABEL, UITheme.TEXT_SECONDARY))
		return
	for ch in KanjiRecognizer.rank(_pad.free_strokes, ContentDB.stroke_models(), 10):
		var b := _char_button(ch)
		b.pressed.connect(func() -> void:
			_pad.clear_free()
			_update_candidates())
		_candidates.add_child(b)


# ---------------------------------------------------------------- 部品で探す

func _show_parts() -> void:
	_picked_parts = []
	_render_parts()


## Components that appear in at least 3 of the unlocked stages' kanji, by stroke count.
func _common_parts() -> Array:
	var count := {}
	for k in ContentDB.unlocked_items("kanji", Progress.stage):
		for p in ContentDB.kanji_parts(k["kanji"]):
			count[p] = int(count.get(p, 0)) + 1
	var out: Array = []
	for p: String in count:
		if int(count[p]) >= 3:
			out.append(p)
	out.sort_custom(func(a: String, b: String) -> bool:
		var sa := ContentDB.strokes(a).size()
		var sb := ContentDB.strokes(b).size()
		return sa < sb if sa != sb else a < b)
	return out


func _render_parts() -> void:
	var v := _tool_card("{部品|ぶひん}で{探|さが}す", "Build a kanji from its parts")
	if Progress.show_explanations():
		v.add_child(UITheme.en("Tap the parts you can see in the kanji (for 休: 亻 and 木). Matching kanji appear below; tap one to add it to the search.", UITheme.SIZE_LABEL))
	var unlocked := {}
	for k in ContentDB.unlocked_items("kanji", Progress.stage):
		unlocked[k["kanji"]] = true
	var parts_of := {}
	var strokes := {}
	for ch: String in ContentDB.parts_index():
		if unlocked.has(ch):
			parts_of[ch] = ContentDB.kanji_parts(ch)
			strokes[ch] = ContentDB.strokes(ch).size()
	var found := KanjiRecognizer.with_parts(_picked_parts, parts_of, strokes)
	# Only parts that still lead somewhere stay tappable.
	var reachable := {}
	if not _picked_parts.is_empty():
		for ch in found:
			for p in parts_of[ch]:
				reachable[p] = true
	var palette := HFlowContainer.new()
	palette.add_theme_constant_override("h_separation", 6)
	palette.add_theme_constant_override("v_separation", 6)
	v.add_child(palette)
	for p: String in _common_parts():
		var b := Button.new()
		b.text = p
		b.custom_minimum_size = Vector2(52, 52)
		b.add_theme_font_size_override("font_size", 26)
		var picked := p in _picked_parts
		if picked:
			UITheme.set_tile(b, UITheme.PRIMARY_TINT, UITheme.PRIMARY)
		else:
			UITheme.set_tile(b)
			b.disabled = not _picked_parts.is_empty() and not reachable.has(p)
		b.pressed.connect(func() -> void:
			if p in _picked_parts:
				_picked_parts.erase(p)
			else:
				_picked_parts.append(p)
			_render_parts())
		palette.add_child(b)
	if _picked_parts.is_empty():
		return
	v.add_child(UITheme.ja("{見|み}つかった{漢字|かんじ}：%d" % found.size(), UITheme.SIZE_LABEL, UITheme.TEXT_SECONDARY))
	var results := HFlowContainer.new()
	results.add_theme_constant_override("h_separation", 8)
	results.add_theme_constant_override("v_separation", 8)
	v.add_child(results)
	for ch in found.slice(0, 40):
		results.add_child(_char_button(ch))
	var reset := UITheme.button("やり直す", false)
	reset.pressed.connect(_show_parts)
	v.add_child(reset)


func _on_selected(index: int) -> void:
	if index >= 0 and index < _results.size():
		show_entry(_results[index])


func show_entry(entry: Dictionary) -> void:
	Progress.discover_word(entry["id"])
	ScreenBase.clear(_entry_box)
	var card := UITheme.card()
	_entry_box.add_child(card)
	var v := UITheme.vbox(12)
	card.add_child(v)

	var head := UITheme.hbox(12)
	v.add_child(head)
	var hw := UITheme.ja(ExamBuilder.headword_markup(entry), UITheme.SIZE_DISPLAY)
	hw.autowrap = false
	head.add_child(hw)
	head.add_child(UITheme.hspacer())
	head.add_child(ScreenBase.speak_button(entry["reading"]))

	v.add_child(UITheme.ja("%s · %s · %s" % [entry["reading"], entry["level"], _markup_category(entry)], UITheme.SIZE_LABEL, UITheme.TEXT_SECONDARY))
	var rank := Progress.rank_of(entry["id"])
	var status := UITheme.hbox(12)
	v.add_child(status)
	status.add_child(UITheme.ja("{習得度|しゅうとくど}：%s" % Mastery.RANK_LABEL_JA[rank], UITheme.SIZE_LABEL, UITheme.SKILL_INK[&"vocab"]))
	if Progress.in_srs(entry["id"]):
		status.add_child(UITheme.ja("{復習中|ふくしゅうちゅう}", UITheme.SIZE_LABEL, UITheme.CORRECT))
	else:
		var study := TileButton.new("{学習|がくしゅう}する", UITheme.SIZE_LABEL, "Study this" if Progress.show_english() else "")
		study.set_state(UITheme.PRIMARY, UITheme.PRIMARY)
		study.set_text_color(UITheme.ON_PRIMARY)
		study.size_flags_horizontal = Control.SIZE_SHRINK_END
		study.pressed.connect(func() -> void:
			if Progress.study_word(entry["id"]):
				_refresh_list()
				show_entry(entry)
			else:
				_entry_box.add_child(ScreenBase.feedback_card("{今日|きょう}はここまで",
					"{今日|きょう}の{新|あたら}しい{言葉|ことば}はもう{十分|じゅうぶん}です。まず{復習|ふくしゅう}しましょう。",
					"Today's new-word budget is used up. Review first.", UITheme.NEUTRAL_TINT, UITheme.NEUTRAL)))
		status.add_child(study)
		set_primary(study)

	v.add_child(UITheme.spacer(4))
	v.add_child(UITheme.ja("{日本語|にほんご}の{意味|いみ}", UITheme.SIZE_H2))
	v.add_child(UITheme.ja(entry["definition_ja"], UITheme.SIZE_BODY_L))
	if Progress.show_explanations():
		v.add_child(UITheme.en("English: " + entry["english"], UITheme.SIZE_BODY_L))

	v.add_child(UITheme.spacer(4))
	v.add_child(UITheme.ja("{例文|れいぶん}", UITheme.SIZE_H2))
	for ex in entry["examples"]:
		var line := UITheme.hbox(8)
		v.add_child(line)
		line.add_child(UITheme.ja(ex["ja"], UITheme.SIZE_BODY_L))
		line.add_child(ScreenBase.speak_button(ex["ja"]))
		if Progress.show_english():
			v.add_child(UITheme.en(ex["en"], UITheme.SIZE_BODY_L))

	var kanji_chars: Array = entry.get("kanji", [])
	if not kanji_chars.is_empty():
		v.add_child(UITheme.spacer(4))
		v.add_child(UITheme.ja("{漢字|かんじ}", UITheme.SIZE_H2))
		var flow := HFlowContainer.new()
		flow.add_theme_constant_override("h_separation", 8)
		v.add_child(flow)
		for ch in kanji_chars:
			var b := TileButton.new(ch, UITheme.SIZE_H2)
			b.disabled = ContentDB.kanji_info(ch).is_empty()
			b.pressed.connect(func() -> void: go(&"kanji", {"kanji": ch}))
			flow.add_child(b)

	var related: Array = entry["related"]
	if not related.is_empty():
		v.add_child(UITheme.spacer(4))
		v.add_child(UITheme.ja("{関連語|かんれんご}", UITheme.SIZE_H2))
		var flow2 := HFlowContainer.new()
		flow2.add_theme_constant_override("h_separation", 8)
		flow2.add_theme_constant_override("v_separation", 8)
		v.add_child(flow2)
		for headword in related:
			var target := ContentDB.word_by_headword(headword)
			var b := TileButton.new(ExamBuilder.headword_markup(target) if not target.is_empty() else _safe(headword), UITheme.SIZE_LABEL,
				ExamBuilder._short_gloss(target["english"]) if not target.is_empty() and Progress.show_english() else "")
			if target.is_empty():
				b.disabled = true
			else:
				b.pressed.connect(func() -> void:
					var i := _results.find(target)
					if i >= 0:
						_list.select(i)
						_list.ensure_current_is_visible()
					show_entry(target))
			flow2.add_child(b)

	v.add_child(UITheme.spacer(4))
	v.add_child(UITheme.label("Source: " + entry["source"], UITheme.SIZE_CAPTION, UITheme.TEXT_DISABLED))
	UITheme.animate_in(card)


## Related headwords not in the dictionary are shown as plain text; drop kanji-only ones to the
## reading-less form so no kanji is drawn without ruby.
func _safe(headword: String) -> String:
	return headword if ExamBuilder._no_kanji(headword) else "…"


func _markup_category(entry: Dictionary) -> String:
	match entry["category"]:
		"noun": return "{名詞|めいし}"
		"pronoun": return "{代名詞|だいめいし}"
		"verb-u": return "{動詞|どうし}（{五段|ごだん}）"
		"verb-ru": return "{動詞|どうし}（{一段|いちだん}）"
		"verb-irregular": return "{動詞|どうし}（{不規則|ふきそく}）"
		"adj-i": return "い{形容詞|けいようし}"
		"adj-na": return "な{形容詞|けいようし}"
		"adverb": return "{副詞|ふくし}"
		"expression": return "{表現|ひょうげん}"
		"conjunction": return "{接続詞|せつぞくし}"
		"counter": return "{助数詞|じょすうし}"
		"particle": return "{助詞|じょし}"
		"interjection": return "{感動詞|かんどうし}"
		"prefix": return "{接頭辞|せっとうじ}"
		"suffix": return "{接尾辞|せつびじ}"
	return entry["category"]
