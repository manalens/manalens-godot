extends "res://addons/manalens/manalens.gd"
## The SDK for the fixture scenario (main.gd, mode `fixtures`): a fixed clock,
## sequential IDs and a fixed device (windows, en-US, no UTC offset), as the
## Device of the Unity tests. `hold` keeps every send until the scenario
## releases it, so the request bodies are the same on every run.

var clock := 1800000000.0  # 2027-01-15T08:00:00Z, the Unity FakeClock
var next_id := 0
var hold := true


func flush() -> void:
	if hold:
		return
	super()


func _now() -> float:
	return clock


func _uuid() -> String:
	next_id += 1
	return "00000000-0000-4000-8000-%012d" % next_id


func _platform() -> String:
	return "windows"


## No crash data: the fixture bodies must not depend on old engine logs on
## this machine (the fixed clock would let any of them match).
func _crash_log_path(_started_at: float) -> String:
	return ""


## Fixed device details (sdks/SPEC.md "Device details", Rules): the same
## full set as the Unity and Unreal test hooks, so the fixtures stay equal.
## vram_mb is here although Godot does not read it. engine_version is the
## fixed Godot test value 4.3.0.stable.
var device := {
	"screen_width": 1920, "screen_height": 1080, "dpi": 96, "refresh_rate": 144.0,
	"os_name": "Windows", "os_version": "10.0.22631",
	"cpu": "AMD Ryzen 7 5800X 8-Core Processor", "cpu_arch": "x86_64", "cpu_cores": 16,
	"memory_bytes": 34359738368, "gpu": "NVIDIA GeForce RTX 3060", "gpu_driver": "560.94",
	"vram_mb": 12288, "rendering_driver": "d3d12",
	"engine_version": {"major": 4, "minor": 3, "patch": 0, "status": "stable"},
}


func _read_device() -> Dictionary:
	return device


func _context() -> Dictionary:
	var context := super()
	context["locale"] = "en-US"
	context.erase("utc_offset")
	return context
