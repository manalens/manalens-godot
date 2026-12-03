@tool
extends EditorExportPlugin

## The Manalens Android plugin (Godot 4.2+ "v2" plugin, P-3032). On an Android
## export with "Use Gradle Build" on, it adds manalens-install-referrer.aar
## (the ManalensInstallReferrer singleton, built by android/build-aar.sh in
## the SDK repo) and the Play Install Referrer library. The SDK uses them to
## send one install_referrer event per install. Without "Use Gradle Build",
## or on other platforms, nothing is added and the SDK skips the referrer.

const AAR := "manalens/android/manalens-install-referrer.aar"  # relative to res://addons/
const DEPENDENCY := "com.android.installreferrer:installreferrer:2.2"


func _get_name() -> String:
	return "ManalensInstallReferrer"


func _supports_platform(platform: EditorExportPlatform) -> bool:
	return platform is EditorExportPlatformAndroid


func _get_android_libraries(_platform: EditorExportPlatform, _debug: bool) -> PackedStringArray:
	return PackedStringArray([AAR])


func _get_android_dependencies(_platform: EditorExportPlatform, _debug: bool) -> PackedStringArray:
	return PackedStringArray([DEPENDENCY])
