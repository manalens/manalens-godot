extends Control
## Manalens Playground: a scene to try the SDK in a few clicks.
## Set your Publishable key in Project > Project Settings > Manalens > General
## (and the endpoint), then run this scene. Each button sends one event.
## Events show in the Manalens app within seconds.

var _status: Label
var _log: RichTextLabel
var _player_id: LineEdit
var _event_count := 0


func _ready() -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	margin.add_child(box)

	var title := Label.new()
	title.text = "Manalens Playground"
	title.add_theme_font_size_override("font_size", 28)
	box.add_child(title)

	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_status)

	_add_button(box, "Track an event (level_complete)", _on_track)
	_add_button(box, "Track an error (SaveFailed)", _on_error)

	_player_id = LineEdit.new()
	_player_id.placeholder_text = "Player ID, for example player_42"
	box.add_child(_player_id)
	_add_button(box, "Identify this player", _on_identify)
	_add_button(box, "Set traits (level 3, difficulty hard)", _on_traits)
	_add_button(box, "Reset (new anonymous ID, new session)", _on_reset)
	_add_button(box, "Send the queue now", _on_flush)

	_log = RichTextLabel.new()
	_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log.scroll_following = true
	box.add_child(_log)

	# The SDK starts at the end of the first frame (auto_init), so refresh after it and then every second.
	var timer := Timer.new()
	timer.wait_time = 1.0
	timer.autostart = true
	timer.timeout.connect(_refresh)
	add_child(timer)
	_refresh()


func _add_button(parent: Node, text: String, callback: Callable) -> void:
	var button := Button.new()
	button.text = text
	button.pressed.connect(callback)
	parent.add_child(button)


func _refresh() -> void:
	if Manalens.get_anonymous_id() == "":
		_status.text = "The SDK is not running. Set the Publishable key and the endpoint in Project > Project Settings > Manalens > General, then run this scene again."
		return
	_status.text = "Anonymous ID: %s\nSession: %s\nQueued events: %d" % [
		Manalens.get_anonymous_id(), Manalens.get_session_id(), Manalens.get_queue_size()]


func _say(text: String) -> void:
	_log.append_text(text + "\n")
	_refresh()


func _on_track() -> void:
	_event_count += 1
	Manalens.track("level_complete", {"level": _event_count, "score": 1200})
	_say("Tracked level_complete (level %d)." % _event_count)


func _on_error() -> void:
	Manalens.track_error("Save failed", {"error_type": "SaveFailed", "severity": "error"})
	_say("Tracked an error: SaveFailed.")


func _on_identify() -> void:
	var id := _player_id.text.strip_edges()
	if id == "":
		_say("Type a player ID first.")
		return
	Manalens.identify(id, {"plan": "playground"})
	_say("Identified as %s." % id)


func _on_traits() -> void:
	Manalens.traits({"level": 3, "difficulty": "hard"})
	_say("Set traits level and difficulty.")


func _on_reset() -> void:
	Manalens.reset()
	_say("Reset. This is a new player now.")


func _on_flush() -> void:
	Manalens.flush()
	_say("Sending the queue.")
