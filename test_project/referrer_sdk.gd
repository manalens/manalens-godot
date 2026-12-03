extends "res://fixture_sdk.gd"
## The fixture SDK on "Android" with a fake install referrer plugin (main.gd,
## mode `install_referrer`). `plugin` null is a build without the plugin.

var plugin: Object = null


func _platform() -> String:
	return "android"


func _install_referrer_source() -> Object:
	return plugin
