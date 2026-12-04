extends Logger
class_name ErrorLog
## Keeps the last errors the engine and scripts report, in release builds too (where the console is
## hidden), so players can see that something went wrong and send a report (設定 › 問題を報告).
## main.gd registers one instance with OS.add_logger(). Loggers can be called from any thread, so
## the buffer is guarded by a mutex and the UI only polls [method take_new].

const KEEP := 40

static var _entries: Array[String] = []
static var _new := 0
static var _mutex := Mutex.new()


func _log_error(function: String, file: String, line: int, code: String, rationale: String,
		_editor_notify: bool, error_type: int, script_backtraces: Array[ScriptBacktrace]) -> void:
	if error_type == ERROR_TYPE_WARNING:
		return
	var where := "%s:%d %s" % [file.get_file(), line, function]
	var text := rationale if rationale != "" else code
	for bt in script_backtraces:
		if bt.get_frame_count() > 0:
			where = "%s:%d %s" % [bt.get_frame_file(0).get_file(), bt.get_frame_line(0), bt.get_frame_function(0)]
			break
	record("%s — %s" % [where, text])


func _log_message(_message: String, _error: bool) -> void:
	pass


## Add an entry (also used by tests).
static func record(text: String) -> void:
	_mutex.lock()
	_entries.append("[%s] %s" % [Time.get_time_string_from_system(), text])
	if _entries.size() > KEEP:
		_entries = _entries.slice(_entries.size() - KEEP)
	_new += 1
	_mutex.unlock()


## How many errors arrived since the last call (for the on-screen notice).
static func take_new() -> int:
	_mutex.lock()
	var n := _new
	_new = 0
	_mutex.unlock()
	return n


static func entries() -> Array[String]:
	_mutex.lock()
	var out := _entries.duplicate()
	_mutex.unlock()
	return out


static func clear() -> void:
	_mutex.lock()
	_entries.clear()
	_new = 0
	_mutex.unlock()


## A plain-text report: app version, platform, device, then the recent errors.
static func report(extra: String = "") -> String:
	var lines: Array[String] = [
		"日本語の世界 v%s" % ProjectSettings.get_setting("application/config/version", "?"),
		"%s %s · %s · %s" % [OS.get_name(), OS.get_version(), OS.get_model_name(), RenderingServer.get_current_rendering_method()],
	]
	if extra != "":
		lines.append(extra)
	var errs := entries()
	lines.append("%d error(s):" % errs.size())
	lines.append_array(errs)
	return "\n".join(lines)
