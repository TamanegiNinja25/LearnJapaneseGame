extends RefCounted
class_name Reminder
## Daily study reminder (Android): one local notification a day at the chosen hour, skipped on
## days the player has already studied. Wraps the plugin "NihongoReminder"
## (tools/android/speech_plugin/io/github/tamanegininja25/reminder/). Other platforms have no
## plugin, so available() is false and 設定 hides the option. Safe to call anywhere. Nothing is
## sent over the network. Must not reference autoloads (the test runner compiles it).

const SINGLETON := "NihongoReminder"  # must differ from this class name: Android singletons become globals
const HOURS: Array[int] = [7, 12, 18, 20, 22]
const DEFAULT_HOUR := 20


static func _plugin() -> Object:
	return Engine.get_singleton(SINGLETON) if Engine.has_singleton(SINGLETON) else null


static func available() -> bool:
	return _plugin() != null


## Turn the reminder on or off at [param hour]:00 with the text for [param stage].
static func configure(on: bool, hour: int, stage: StringName, english: bool) -> void:
	var p := _plugin()
	if p:
		var m := message(stage, english)
		p.call("configure", on, hour, 0, m[0], m[1], m[2])


## The player studied today: skip today's reminder (and clear one already showing).
static func mark_studied() -> void:
	var p := _plugin()
	if p:
		p.call("markStudied")


## False when the phone blocks this app's notifications (or there is no plugin).
static func can_notify() -> bool:
	var p := _plugin()
	return p != null and bool(p.call("canNotify"))


## Ask for the notification permission (Android 13+ shows a system dialog).
static func request_permission() -> void:
	var p := _plugin()
	if p:
		p.call("requestPermission")


## [title, text, channel name] for the notification. Notifications cannot show furigana, so
## the Japanese is kana only; beginners get spaces between words and an English line.
static func message(stage: StringName, english: bool) -> Array[String]:
	var beginner := stage == &"N5" or stage == &"N4"
	var title := "にほんごの せかい" if beginner else "にほんごのせかい"
	var text := "きょうの れんしゅう、まだ です。5ふん だけ やりませんか？" if beginner \
		else "きょうのれんしゅうは、まだです。5ふんだけ、やってみませんか？"
	if english:
		text += "\nYou haven't studied today. Just five minutes?"
	return [title, text, "まいにちの おしらせ (Daily reminder)" if english else "まいにちの おしらせ"]
