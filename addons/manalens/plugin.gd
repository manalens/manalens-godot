@tool
extends EditorPlugin

## Adds the Manalens autoload when the plugin is enabled and removes it
## when the plugin is disabled. Adds the Manalens section of Project Settings,
## the Manalens dock, and the Android export plugin (the Play Install Referrer).

const AUTOLOAD_NAME := "Manalens"
const Settings := preload("res://addons/manalens/settings.gd")
const Dock := preload("res://addons/manalens/dock.gd")
const AndroidExport := preload("res://addons/manalens/android/export_plugin.gd")

var _dock: Control
var _android_export: EditorExportPlugin


func _enable_plugin() -> void:
	add_autoload_singleton(AUTOLOAD_NAME, "res://addons/manalens/manalens.gd")


func _disable_plugin() -> void:
	remove_autoload_singleton(AUTOLOAD_NAME)


func _enter_tree() -> void:
	if Settings.register():
		ProjectSettings.save()
	_dock = Dock.new()
	_dock.editor_settings = get_editor_interface().get_editor_settings()
	add_control_to_dock(DOCK_SLOT_RIGHT_UL, _dock)
	_android_export = AndroidExport.new()
	add_export_plugin(_android_export)


func _exit_tree() -> void:
	if _dock != null:
		remove_control_from_docks(_dock)
		_dock.queue_free()
		_dock = null
	if _android_export != null:
		remove_export_plugin(_android_export)
		_android_export = null
