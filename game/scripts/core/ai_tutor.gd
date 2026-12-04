extends RefCounted
class_name AiTutor
## AIと話す: casual conversation with Claude acting as a friendly Japanese partner who teaches as
## it talks. Pure helpers: the chat screen sends the request with HTTPRequest using the player's
## own Anthropic API key (opt-in; the only network use besides the update check).
##
## Raw HTTP (GDScript has no Anthropic SDK): POST /v1/messages with structured output, so every
## reply arrives as JSON the game can render with furigana:
##   {"reply_ja": markup, "reply_en": str, "correction_ja": markup or "", "correction_en": str or ""}

const URL := "https://api.anthropic.com/v1/messages"
const MODEL := "claude-opus-5-5"
## Server-side fallback on a policy decline (the "default" form routes by category).
const FALLBACK_BETA := "server-side-fallback-2026-07-01"
## A conversation is restarted after this many exchanges (history is append-only, never trimmed).
const MAX_EXCHANGES := 30

const SCHEMA := {
	"type": "object",
	"properties": {
		"reply_ja": {"type": "string"},
		"reply_en": {"type": "string"},
		"correction_ja": {"type": "string"},
		"correction_en": {"type": "string"},
	},
	"required": ["reply_ja", "reply_en", "correction_ja", "correction_en"],
	"additionalProperties": false,
}

const LEVEL_HINT := {
	&"N5": "a beginner (JLPT N5): use very short, simple sentences, です/ます style, basic words only",
	&"N4": "an upper beginner (JLPT N4): short sentences, polite style, common everyday words",
	&"N3": "an intermediate learner (JLPT N3): natural everyday Japanese, casual or polite to match them",
	&"N2": "an upper intermediate learner (JLPT N2): natural Japanese at normal speed and vocabulary",
	&"N1": "an advanced learner (JLPT N1): fully natural Japanese, idioms welcome",
	&"MASTERY": "a near-native speaker: talk exactly as you would with a Japanese friend",
}


## The system prompt: who the partner is, the learner's level and some words they know.
static func system_prompt(stage: StringName, known_words: Array, show_english: bool) -> String:
	var words := "、".join(known_words.slice(0, 60))
	return """You are a friendly Japanese conversation partner in a language-learning game. Talk like a real person chatting with a friend: warm, curious, a little playful, never like a textbook or a quiz. The learner is %s.

How to reply:
- Answer in Japanese at their level, 1 to 3 short sentences, and usually end with a natural question so the conversation keeps going. Share small opinions and experiences of your own like a person would.
- Write every kanji in reply_ja with its reading as {漢字|かな} markup, for example {今日|きょう}は{暑|あつ}いですね。 Never leave a kanji without markup. Kana and punctuation stay as they are.
- reply_en is a natural English translation of reply_ja.
- If the learner's last message has a mistake or sounds unnatural, put the natural way to say what they meant in correction_ja (same {漢字|かな} markup) and a one-sentence English explanation in correction_en. Otherwise leave both as empty strings. Correct gently and only what matters; do not mention small typos.
- If they write in English or romaji, reply in Japanese anyway and use correction_ja to show how to say their message in Japanese.
- %s
- Keep it safe and friendly for all ages.

Words the learner already knows (prefer these): %s""" % [
		LEVEL_HINT.get(stage, LEVEL_HINT[&"N5"]),
		"Explanations in correction_en may be detailed." if show_english else "Keep correction_en very short.",
		words if words != "" else "(none yet)",
	]


## The request body for [param history] (alternating user/assistant messages as sent and received).
static func request_body(system: String, history: Array) -> Dictionary:
	return {
		"model": MODEL,
		"max_tokens": 16000,
		"system": system,
		"messages": history,
		"output_config": {"effort": "low", "format": {"type": "json_schema", "schema": SCHEMA}},
		"fallbacks": "default",
	}


static func headers(api_key: String) -> PackedStringArray:
	return PackedStringArray([
		"content-type: application/json",
		"x-api-key: " + api_key,
		"anthropic-version: 2023-06-01",
		"anthropic-beta: " + FALLBACK_BETA,
	])


## The assistant content to append to the history: the returned blocks unchanged (append-only),
## except that after a mid-output fallback the blocks before the last `fallback` marker that the
## API says not to echo (thinking, tool use) are left out.
static func content_to_echo(content: Array) -> Array:
	var last_fallback := -1
	for i in content.size():
		if content[i] is Dictionary and (content[i] as Dictionary).get("type", "") == "fallback":
			last_fallback = i
	var out: Array = []
	for i in content.size():
		var block: Dictionary = content[i]
		var kind := String(block.get("type", ""))
		if i < last_fallback and kind in ["thinking", "redacted_thinking", "tool_use", "server_tool_use"]:
			continue
		out.append(block)
	return out


## Read a response: {"ok": true, "reply_ja", "reply_en", "correction_ja", "correction_en",
## "content"} or {"ok": false, "error": markup}. [param code] is the HTTP status.
static func parse(code: int, body: String) -> Dictionary:
	var data: Variant = JSON.parse_string(body)
	if code == 401:
		return {"ok": false, "error": "APIキーが{正|ただ}しくありません。{設定|せってい}で{確認|かくにん}してください。"}
	if code == 429:
		return {"ok": false, "error": "{混|こ}み{合|あ}っています。{少|すこ}し{待|ま}ってからもう{一度|いちど}。"}
	if code >= 500 or code == 529:
		return {"ok": false, "error": "サーバーが{混|こ}んでいます。もう{一度|いちど}{試|ため}してください。"}
	if code != 200 or not data is Dictionary:
		var msg := ""
		if data is Dictionary and (data as Dictionary).get("error") is Dictionary:
			msg = String(((data as Dictionary)["error"] as Dictionary).get("message", ""))
		return {"ok": false, "error": "エラー（%d）%s" % [code, ("：" + msg) if msg != "" else ""]}
	var d: Dictionary = data
	if d.get("stop_reason", "") == "refusal":
		return {"ok": false, "error": "その{話題|わだい}には{答|こた}えられません。{別|べつ}の{話|はなし}をしましょう。"}
	var content: Array = d.get("content", [])
	var text := ""
	for block: Variant in content:
		if block is Dictionary and (block as Dictionary).get("type", "") == "text":
			text += String((block as Dictionary).get("text", ""))
	var reply: Variant = JSON.parse_string(text)
	if not reply is Dictionary:
		return {"ok": false, "error": "{返事|へんじ}を{読|よ}めませんでした。もう{一度|いちど}。"}
	var r: Dictionary = reply
	return {
		"ok": true,
		"reply_ja": String(r.get("reply_ja", "")),
		"reply_en": String(r.get("reply_en", "")),
		"correction_ja": String(r.get("correction_ja", "")),
		"correction_en": String(r.get("correction_en", "")),
		"content": content_to_echo(content),
	}
