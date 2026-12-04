extends Control
## Manalens Playground: try the SDK without writing code.
##
## 1. Enable the plugin in Project > Project Settings > Plugins.
## 2. Paste your Publishable key in Project Settings > Manalens.
## 3. Open this scene and press F6 (Run Current Scene).
##
## The buttons call the SDK. The panel on the right shows the SDK state, the
## result of the last send, and the last events in the queue. Events from
## this scene arrive in your project like the events of your game.

var _sdk: Node
var _status: Label
var _events: TextEdit
var _user_id: LineEdit
var _event_name: LineEdit


func _ready() -> void:
	_sdk = get_node_or_null("/root/Manalens")
	_build_ui()
	if _sdk == null:
		_status.text = "The Manalens autoload is missing.\nEnable the plugin in Project > Project Settings > Plugins, then run this scene again."
		return
	var timer := Timer.new()
	timer.wait_time = 0.5
	timer.autostart = true
	timer.timeout.connect(_refresh)
	add_child(timer)
	_refresh()


func _build_ui() -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	add_child(margin)
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 24)
	margin.add_child(columns)

	var actions := VBoxContainer.new()
	actions.custom_minimum_size = Vector2(320, 0)
	actions.add_theme_constant_override("separation", 8)
	columns.add_child(actions)
	_add_heading(actions, "Manalens Playground")

	_event_name = LineEdit.new()
	_event_name.text = "level_complete"
	_event_name.placeholder_text = "Event name"
	actions.add_child(_event_name)
	_add_button(actions, "Track event", _on_track)
	_add_button(actions, "Track error", _on_track_error)

	_user_id = LineEdit.new()
	_user_id.text = "player_123"
	_user_id.placeholder_text = "User ID"
	actions.add_child(_user_id)
	_add_button(actions, "Identify", _on_identify)
	_add_button(actions, "Reset (sign out)", _on_reset)

	_add_button(actions, "Consent: grant", func(): _call("set_consent", [true]))
	_add_button(actions, "Consent: revoke", func(): _call("set_consent", [false]))
	_add_button(actions, "Send now (flush)", func(): _call("flush", []))

	var state := VBoxContainer.new()
	state.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	state.add_theme_constant_override("separation", 8)
	columns.add_child(state)
	_add_heading(state, "SDK state")
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	state.add_child(_status)
	_add_heading(state, "Recent events (newest first)")
	_events = TextEdit.new()
	_events.editable = false
	_events.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_events.size_flags_vertical = Control.SIZE_EXPAND_FILL
	state.add_child(_events)


func _add_heading(parent: Control, text: String) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 20)
	parent.add_child(label)


func _add_button(parent: Control, text: String, callback: Callable) -> void:
	var button := Button.new()
	button.text = text
	button.pressed.connect(callback)
	parent.add_child(button)


func _call(method: String, args: Array) -> void:
	if _sdk != null:
		_sdk.callv(method, args)
		_refresh()


func _on_track() -> void:
	var event := _event_name.text.strip_edges()
	if event != "":
		_call("track", [event, {"source": "playground", "score": randi_range(100, 2000)}])


func _on_track_error() -> void:
	_call("track_error", ["Playground test error", {"error_type": "PlaygroundTest", "properties": {"source": "playground"}}])


func _on_identify() -> void:
	var id := _user_id.text.strip_edges()
	if id != "":
		_call("identify", [id, {"plan": "playground"}])


func _on_reset() -> void:
	_call("reset", [])


func _refresh() -> void:
	if _sdk == null:
		return
	var tracking: bool = _sdk.is_tracking()
	var lines := PackedStringArray()
	lines.append("Tracking: %s" % ("yes" if tracking else "no"))
	if not tracking:
		lines.append("Not tracking: check the Publishable key in Project Settings > Manalens, or grant consent in consent mode.")
	lines.append("Anonymous ID: %s" % _sdk.get_anonymous_id())
	lines.append("Session ID: %s" % _sdk.get_session_id())
	lines.append("Queued events: %d" % _sdk.get_queue_size())
	var result: String = _sdk.get_last_send_result()
	lines.append("Last send: %s" % (result if result != "" else "none yet"))
	_status.text = "\n".join(lines)
	var recent: Array[String] = _sdk.get_recent_events()
	var rows := PackedStringArray()
	for i in range(recent.size() - 1, -1, -1):
		rows.append(_summary(recent[i]))
	_events.text = "\n".join(rows)


## One line for an event: the type, the name, the user, and the properties.
## get_recent_events() has the whole JSON, with the context.
func _summary(json: String) -> String:
	var event = JSON.parse_string(json)
	if typeof(event) != TYPE_DICTIONARY:
		return json
	var name := String(event.get("event", ""))
	var line := String(event.get("type", "")) + ("" if name == "" else " " + name)
	if String(event.get("user_id", "")) != "":
		line += "  user=" + String(event.user_id)
	for key in ["properties", "traits"]:
		if event.get(key) is Dictionary and not event[key].is_empty():
			line += "  " + JSON.stringify(event[key])
	return line
