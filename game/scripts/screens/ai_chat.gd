extends ScreenBase
## AIと話す: free, casual conversation with an AI partner who teaches as it talks (AiTutor).
## Opt-in: needs the player's own Anthropic API key (設定 › AIと話す). Replies show furigana, an
## English line when English help is on, and a gentle correction of the player's last message.
## The player types (romaji converts to kana) or speaks (Android); replies are read aloud.

var _history: Array = []        # messages sent to the API, append-only
var _exchanges := 0
var _log: VBoxContainer
var _input: LineEdit
var _send: Button
var _status: VBoxContainer
var _request: HTTPRequest
var _waiting := false


func _ready() -> void:
	make_column(UITheme.COLUMN_WIDTH)
	add_title("AIと{話|はな}す", "Chat with AI")
	if Progress.ai_key() == "":
		_setup_card()
		return
	if Progress.show_explanations():
		column.add_child(UITheme.en("Chat about anything in Japanese. Your partner replies at your level and gently corrects you. Uses your own API key; messages go to Anthropic.", UITheme.SIZE_LABEL))
	_log = UITheme.vbox(UITheme.GAP)
	column.add_child(_log)
	_status = UITheme.vbox(2)
	column.add_child(_status)
	var row := UITheme.hbox(12)
	column.add_child(row)
	_input = LineEdit.new()
	_input.placeholder_text = "にほんごで（romaji → かな）"
	_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_input.custom_minimum_size.y = 56
	_input.text_changed.connect(func(t: String) -> void:
		if Romaji.has_latin(t):
			var conv := Romaji.to_hiragana(t)
			if conv != t:
				_input.text = conv
				_input.caret_column = conv.length())
	_input.text_submitted.connect(func(_t: String) -> void: _submit(_input.text))
	row.add_child(_input)
	_send = UITheme.button("送る")
	_send.pressed.connect(func() -> void: _submit(_input.text))
	row.add_child(_send)
	setup_text_input(_input)
	var tools := HFlowContainer.new()
	tools.add_theme_constant_override("h_separation", 8)
	column.add_child(tools)
	if SpeechInput.available():
		var mic := MicButton.new("● 話す")
		mic.heard.connect(func(heard: Array[String]) -> void: _submit(heard[0]))
		tools.add_child(mic)
	var fresh := UITheme.button("新しい話題", false)
	fresh.pressed.connect(_restart)
	tools.add_child(fresh)
	_request = HTTPRequest.new()
	_request.timeout = 90.0
	_request.request_completed.connect(_on_response)
	add_child(_request)
	_restart()


func _setup_card() -> void:
	var card := UITheme.card()
	column.add_child(card)
	var v := UITheme.vbox(UITheme.GAP)
	card.add_child(v)
	v.add_child(UITheme.ja("AIと{日本語|にほんご}で{自由|じゆう}に{話|はな}せます。", UITheme.SIZE_H2))
	v.add_child(UITheme.ja("{使|つか}うにはAnthropicのAPIキーが{必要|ひつよう}です。{設定|せってい}で{入力|にゅうりょく}してください。", UITheme.SIZE_BODY))
	v.add_child(UITheme.en("This optional mode needs your own Anthropic API key (console.anthropic.com › API keys). Usage is billed to your Anthropic account, usually well under a cent per message. Your messages are sent to Anthropic. Besides this mode, the game only goes online to check for updates.", UITheme.SIZE_LABEL))
	var go_settings := UITheme.button("設定へ")
	go_settings.pressed.connect(func() -> void: go(&"settings"))
	v.add_child(go_settings)
	set_primary(go_settings)


func _restart() -> void:
	_history = []
	_exchanges = 0
	ScreenBase.clear(_log)
	_say_status("", "")
	# The partner opens the conversation, so the player always has something to answer.
	_history.append({"role": "user", "content": "（会話を始めてください。挨拶して、私に簡単な質問を一つしてください。）"})
	_post()


func _submit(text: String) -> void:
	var msg := text.strip_edges()
	if msg == "" or _waiting:
		return
	if _exchanges >= AiTutor.MAX_EXCHANGES:
		_say_status("{長|なが}くなったので、{新|あたら}しい{話題|わだい}で{始|はじ}めましょう。", "This conversation is long; starting a new topic.")
		_restart()
		return
	_input.text = ""
	_bubble(msg, "", true)
	_history.append({"role": "user", "content": msg})
	_exchanges += 1
	Progress.record_sample(&"ai_chat", Srs.C_CORRECT)
	Progress.bump_daily("conversations_ai")
	_post()


func _post() -> void:
	_waiting = true
	_send.disabled = true
	_say_status("{考|かんが}えています…", "")
	var system := AiTutor.system_prompt(Progress.stage, _known_words(), Progress.show_english())
	var body := JSON.stringify(AiTutor.request_body(system, _history))
	var err := _request.request(AiTutor.URL, AiTutor.headers(Progress.ai_key()), HTTPClient.METHOD_POST, body)
	if err != OK:
		_done_waiting()
		_say_status("{接続|せつぞく}できませんでした。", "Could not connect (%s)." % error_string(err))


func _on_response(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_done_waiting()
	if result != HTTPRequest.RESULT_SUCCESS:
		_say_status("{接続|せつぞく}できませんでした。インターネットを{確認|かくにん}してください。", "No connection.")
		# The unanswered user turn stays; the next message is merged into it.
		return
	var r := AiTutor.parse(code, body.get_string_from_utf8())
	if not r["ok"]:
		_say_status(r["error"], "")
		return
	_history.append({"role": "assistant", "content": r["content"]})
	_say_status("", "")
	if String(r["correction_ja"]) != "":
		_correction(r["correction_ja"], r["correction_en"])
	_bubble(r["reply_ja"], r["reply_en"], false)
	Speech.speak(r["reply_ja"])


func _done_waiting() -> void:
	_waiting = false
	if is_instance_valid(_send):
		_send.disabled = false


func _bubble(markup: String, english: String, mine: bool) -> void:
	var card := UITheme.card(UITheme.PRIMARY_TINT if mine else UITheme.SURFACE, UITheme.PRIMARY if mine else UITheme.BORDER)
	card.size_flags_horizontal = Control.SIZE_SHRINK_END if mine else Control.SIZE_SHRINK_BEGIN
	card.custom_minimum_size.x = minf(640.0, content_width() * 0.8)
	var v := UITheme.vbox(4)
	card.add_child(v)
	var head := UITheme.hbox(8)
	v.add_child(head)
	head.add_child(UITheme.ja("あなた" if mine else "AI", UITheme.SIZE_CAPTION, UITheme.TEXT_SECONDARY))
	if not mine:
		head.add_child(ScreenBase.speak_button(markup))
	v.add_child(UITheme.ja(markup, UITheme.SIZE_BODY))
	if english != "" and Progress.show_english():
		v.add_child(UITheme.en(english, UITheme.SIZE_LABEL))
	_log.add_child(card)
	UITheme.animate_in(card)
	_scroll_to_end()


func _correction(markup: String, english: String) -> void:
	var card := UITheme.card(UITheme.NEUTRAL_TINT, UITheme.NEUTRAL)
	var v := UITheme.vbox(4)
	card.add_child(v)
	v.add_child(UITheme.ja("{自然|しぜん}な{言|い}い{方|かた}：%s" % markup, UITheme.SIZE_LABEL))
	if english != "":
		v.add_child(UITheme.en(english, UITheme.SIZE_LABEL))
	_log.add_child(card)


func _say_status(markup: String, english: String) -> void:
	ScreenBase.clear(_status)
	if markup != "":
		_status.add_child(UITheme.ja(markup, UITheme.SIZE_LABEL, UITheme.TEXT_SECONDARY))
	if english != "" and Progress.show_explanations():
		_status.add_child(UITheme.en(english, UITheme.SIZE_LABEL))


func _scroll_to_end() -> void:
	await get_tree().process_frame
	if is_instance_valid(scroll):
		scroll.scroll_vertical = int(scroll.get_v_scroll_bar().max_value)


## Words the player knows best (Familiar and above), as plain headwords.
func _known_words() -> Array:
	var out: Array = []
	for id: String in Progress.words:
		if int(Progress.words[id]["rank"]) >= Mastery.Rank.FAMILIAR:
			var w := ContentDB.word(id)
			if not w.is_empty():
				out.append(w["headword"])
		if out.size() >= 60:
			break
	return out
