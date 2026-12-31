# Changelog

## 0.18.1 (2027-01-01)

- The SDK logs a warning when `endpoint` or `api_endpoint` is an `http://` URL, because the data is then sent without encryption. The SDK still sends. A server on the same machine (`localhost`, `127.0.0.1`, `[::1]`) gives no warning.
- Editor dock: the test event no longer stops with a script error when the `errors` field of the answer is not a list.

## 0.18.0 (2026-12-25)

- Mobile games are not supported. Manalens is for games on PC, Mac, Linux, consoles, and the web, so the code for Android and iOS is removed:
  - The Google Play install referrer. The SDK sends no `install_referrer` event. The folder `addons/manalens/android` (the export plugin and the AAR) is removed. If you update by copying the addon, delete the old `addons/manalens` folder first.
  - `context.system.device_model`, and the Android and iOS rules for `os_version` and `graphics_api`.
- The platform values `android` and `ios` and the storefront value `play` are removed. The ingestion API does not accept them. A build for a platform that the SDK does not name, such as Android, sends `other`.
- Desktop and web builds send the same events as before.

## 0.17.0 (2026-12-22)

- Cross-domain links have a new code for each link: `get_cross_domain_url()` now puts a random link code (a UUID, version 8) in `mn_aid`, not the anonymous ID. The SDK sends one `alias` event with `link_id`, so Manalens knows that the code belongs to this game install. Only the first browser that opens a link joins the player, so a shared link no longer joins other players. The anonymous ID is no longer in the URL.
  - Calls in the same 60 seconds return the same code and send one event. Call the function when the player clicks.
  - When the event is not recorded (for example, `before_send` drops it), the URL is returned unchanged.
  - Your website needs no change.
- Tests: the mode `cross_domain` checks the code, the event, the reuse, and `reset()`.

## 0.16.0 (2026-12-05)

- itch.io link (P-2856): the SDK now links the itch.io account of the player. Manalens then marks itch.io buyers as owners with no server code. Add `scope = "profile:me"` to the `play` action in your `.itch.toml` file. The itch.io app then sets the `ITCHIO_API_KEY` environment variable. After consent, once per launch, the SDK posts this key to `<api_endpoint>/v0/link`. It waits for the first accepted event batch of the launch, plus 20 seconds, as `steam_link` does. Outside the itch.io app the SDK does nothing.
  - New option and Project Setting `itch_link`, default `true`.
  - New function `link_itch(key = "")`. With no argument it reads `ITCHIO_API_KEY`. A call before consent waits for `set_consent(true)`. `set_consent(false)` and `reset()` cancel it.
  - New signal `itch_linked(linked, status, code)`.
  - A `409 ITCH_NOT_CONNECTED` answer stops the link for this launch with no warning. A `400` is not sent again. A `429` with `Retry-After` (60 s or less) is tried once more.
  - The SDK never logs or saves the key, and never puts it in an event.
  - The Steam link and the itch.io link share one request at a time. If both are on, the itch.io link runs after the Steam link.
- Tests: a new mode `itch_link`. `run-tests.mjs` removes `ITCHIO_API_KEY` from the environment of each run.

## 0.15.1 (2026-12-05)

- The `README.md`, `LICENSE`, and `CHANGELOG.md` of the download are now inside `addons/manalens/`. The download has only the `addons/manalens` folder, so these files do not clash with the files of other assets.

## 0.15.0 (2026-12-04)

- New Playground sample (`addons/manalens/samples/playground/playground.tscn`): buttons for track, track_error, identify, reset, consent, and flush, and a panel with `is_tracking()`, the last send result, and the recent events. Run it with **F6** after you paste the Publishable key in Project Settings.

## 0.14.1 (2026-12-04)

- `library_version` is now the version of the addon. Version 0.14.0 sent `0.13.0` in `context.library_version`.

## 0.14.0 (2026-12-04)

- Check that events arrive (P-3042): three new functions, the same as `IsTracking`, `LastSendResult`, and `RecentEvents` in the Unity SDK.
  - `is_tracking() -> bool` is `true` when the SDK records events. It is `false` before `init()`, when `enabled` is `false`, before consent in consent mode, and after `set_consent(false)`.
  - `get_last_send_result() -> String` gives the result of the last send, for example `HTTP 202: 12 events stored`. It is `""` before the first answer. Other texts: `HTTP 202: 11 events stored, 1 refused (INVALID_EVENT)`, `HTTP 400 <reason>: 12 events dropped`, `HTTP 503: kept in the queue, sent again later`, `HTTP 413: batch of 20 events too large, sent again in batches of 10`, and `network error: kept in the queue, sent again later`.
  - `get_recent_events() -> Array[String]` gives the JSON of the last 20 queued events, oldest first. Sent events stay in the list. `set_consent(false)` clears it. `reset()` does not clear it. Events that a past launch left in the queue file are not in the list.
- Tests: a new mode `check_events` (before `init()`, `enabled = false`, consent mode, the last 20 events, the text of each answer, `reset()`, and `set_consent(false)`). The fake transport of `test_project/batch_sdk.gd` can now give a network error and a response body.

## 0.13.0 (2026-12-04)

- `game_updated` (P-2978): at launch, after `game_open`, the SDK sends `game_updated` when the saved `app_version` or `build` is not the current one. It has `previous_version` and `previous_build`, the values of the last launch; an empty value is left out, and with no saved value there is no event. It follows the rules of `game_open`: after consent, not on a dedicated server build without `track_server_builds`, and written to disk at once. Never on the first open, and never in an editor run. Then the SDK saves the current values in the new `[app]` section of `user://manalens.cfg`. An editor run does not change the saved values. The first launch with this version saves the values and sends no `game_updated`.
- Editor build (P-2978): new option and Project Setting `editor_build`, default `"dev"`. In an editor run (`OS.has_feature("editor")`: Play in the editor, or the editor binary with `--path`), `context.app.build` is the editor build in place of `build`, so you can filter editor runs out with no change to `build`. An empty `editor_build` sends `build`. An exported game always sends `build`. The same as **Editor Build** in the Unreal SDK. The `previous_build` of `game_crash` is the build that the crashed run sent.
- Storefront `steam` (P-2978): with no `storefront` option, when the SDK finds the Steam API (the GodotSteam addon with Steam running, where it reads the Steam App ID for `store_app_id`), the storefront is `steam`. Steam is also read for this when `store_app_id` is set. A value that you set always wins.
- Tests: new modes `game_updated`, `editor_build`, and `steam_storefront`. The headless tests run with the editor binary, so `test_project/main.gd` marks them as game runs. The fixtures add `game_updated` to the second launch (`previous_version` `1.4.0`, `previous_build` `571`), after `game_open`, and the library version.

## 0.12.2 (2026-12-04)

- `context.system.memory_mb` is now rounded down (was rounded to the nearest MB), as in the Unity and Unreal SDKs. Memory under 1 MB is left out.
- An empty `context.locale` is now left out (was `""`), as in the Unity and Unreal SDKs.

## 0.12.1 (2026-12-04)

- Fix: on Android, `context.system.os_version` was missing. `OS.get_version()` gives `<API level>.<build number>` there (`35.12592187` on Android 15), which is not a valid version. The SDK now reads the release version from `OS.get_version_alias()` (`15`, Godot 4.3 and later). Found on an Android 15 emulator.

## 0.12.0 (2026-12-03)

- Device details are now exact (P-3029). The SDK sends the values that the engine gives, read once in `init()`, in place of the coarse values of 0.11.0. `context.screen` is `{width, height, dpi, refresh_rate}` (`DisplayServer.screen_get_size()`, `screen_get_dpi()`, and `screen_get_refresh_rate()` with two decimals). `context.system` is `{os_version, cpu, cpu_arch, cpu_cores, memory_mb, gpu, gpu_driver, graphics_api, device_model}`: `os_version` is the numeric OS version (`10.0.22631` on Windows, `14.5.0` on macOS, `14` on Android, and on Linux the kernel version without its suffix, `6.5.0`, read from `/proc/sys/kernel/osrelease` because `OS.get_version()` gives the distribution version there; 0.11.0 sent that distribution version), `cpu` is `OS.get_processor_name()`, `cpu_arch` is `x64`, `x86`, `arm64`, `arm`, or `other`, `cpu_cores` is the exact `OS.get_processor_count()`, `memory_mb` is the physical memory in MB, `gpu_driver` is the driver version from `OS.get_video_adapter_driver_info()` (Windows and Linux), `graphics_api` is `d3d12`, `vulkan`, `metal`, `opengl`, `opengles` (the Compatibility renderer on Android and iOS, and `opengl3_es` or `opengl3_angle`), `webgl2` (a web export), or `other`, and `device_model` is `OS.get_model_name()` on Android and iOS only. New `context.app.engine_version`: the Godot version as `major.minor.patch.status` (`4.3.0.stable`). No `vram_mb`: Godot gives no reliable value. A headless build sends no screen, GPU, or graphics API values. `memory_gb` is no longer sent. Text values have control characters changed to spaces, then are trimmed and cut. Unknown values and empty objects are left out, and `before_send` cannot change `screen`, `system`, or `app`, as before. Still no serial numbers, no device or hardware IDs, no advertising IDs, and no MAC addresses. Breaking: the static functions `major_os_version()`, `cpu_cores_band()`, and `memory_gb_band()` are removed; the new ones are `os_version_of()`, `cpu_arch_of()`, `graphics_api_of()`, and `engine_version_of()`. Needs a collector that accepts the exact fields.
- Android Play Install Referrer (P-3032): on Android, the SDK reads the Google Play Install Referrer once per install and sends one `install_referrer` track event with `referrer`, `referrer_click_s`, and `install_begin_s` (the times are left out when Play gives 0). It asks at `init()` after consent, when the storefront is `play` or not set. A sent event, and a "feature not supported" or "developer error" answer, are remembered in `manalens.cfg`, so the SDK does not ask again; a sent event only once the queue file with it is written, so a failed queue write asks again at the next launch; when the Play service is unavailable or gives no answer, it asks again at the next launch. It needs **Use Gradle Build** in the Android export preset: the addon's new Android export plugin then adds `addons/manalens/android/manalens-install-referrer.aar` (a Godot 4.2+ Android plugin) and the `com.android.installreferrer:installreferrer:2.2` library. Without Gradle builds, and on other platforms, the SDK skips it with no error. No advertising ID, no runtime permission, no prompt. The plugin source and its build script are in `android/` in the repo.
- Tests: the `device_details` mode checks the exact values, the OS version rules, and the `cpu_arch` and `graphics_api` mappings. The fixture SDK gives the full fixed set of the spec (also `vram_mb` and `gpu_driver`, which Godot does not read) and engine version `4.3.0.stable`, so the fixtures equal the other game SDKs. A new mode `install_referrer` uses a fake plugin singleton (each answer code, retries across launches, storefronts, consent, a failed queue write). The install referrer is not tested on a device.
- Breaking: `get_handoff_url(url)` is renamed `get_cross_domain_url(url)`, and the link parameter is `mn_aid=<anonymous id>` without a timestamp (was `mana_handoff=<anonymous ID>.<unix seconds>`). The SDK has no alias for the old name. Open your website from the game: `get_cross_domain_url(url)` adds `mn_aid=<anonymous ID>`. The web SDK on your website links the browser to this game install (an `alias` event), so reports count one player. The link does not expire, so you can make it at any time. The query and the fragment are kept, and a `mn_aid` that is already in the URL is replaced. Before consent, after opt-out, or without an anonymous ID, the URL is returned unchanged, as before.
- Tests: the mode `link` is now `cross_domain` (a plain URL, a query, a fragment, both, an old `mn_aid` replaced, before consent, after `reset()`, after opt-out). The fixtures change only by a line number in `main.gd`.

## 0.11.0 (2026-11-29)

- Device details (P-2893): every event has `context.screen` `{width, height}` (the primary screen in pixels) and `context.system` `{os_version, gpu, cpu_cores, memory_gb}`. The values are coarse, so they cannot help to fingerprint a player. `os_version` is the major OS version only, from `OS.get_version()`: `11` or `10` on Windows (a build of 22000 or more is `11`), `14` on macOS (`10.15` for macOS 10), `6.5` on Linux (the first two numbers of the kernel), the first number on other platforms. `gpu` is `RenderingServer.get_video_adapter_name()` (control characters become spaces, then trimmed and cut to 128 characters). `cpu_cores` is the band of `OS.get_processor_count()` (`1`, `4`, `6`, `8`, `12`, or `16`), and `memory_gb` is the band of `OS.get_memory_info()["physical"]` rounded to GB (`1`, `4`, `8`, `12`, `16`, `24`, `32`, or `64`): the largest band that is not more than the value. The screen is `DisplayServer.screen_get_size()`. The SDK reads them once in `init()`. A value that the engine does not give (an empty string or 0, as in a headless or web build), memory that rounds to 0 GB, and a version that does not match are left out, and an empty object is left out. `before_send` can read `screen` and `system` but cannot change them. No CPU name, no exact core count, no exact memory, no OS build, no serial numbers, no device IDs, no driver versions. New static functions: `major_os_version()`, `cpu_cores_band()`, and `memory_gb_band()`. Needs a collector that accepts `context.screen` and `context.system`.
- Tests: a new mode `device_details` (the major OS version rules, both bands at their edges, memory rounding, no CPU name, control characters, empty values, read once in `init()`, `before_send` cannot change the values). The fixture SDK uses fixed device values, so the fixtures add the same `screen` and `system` as the Unity fixtures, and the library version.

## 0.10.0 (2026-11-29)

- Store app ID (P-2905): every event has `context.app.store_app_id`, the Steam App ID of the running build as text (for example `"1234560"`). A Steam demo has its own App ID, so Manalens can tell the demo from the full game. With the GodotSteam addon and Steam running, the SDK reads it with `Steam.getAppID()`, with no code from the game. If the game starts Steam after the SDK, the SDK tries again on the flush timer, as `auto_identify` does (about one minute). It reads only the App ID from Steam. The new option and Project Setting `store_app_id` sets the value by hand and wins over Steam. Only 1 to 10 digits are sent; another value is ignored with a warning. Without a value and without Steam, the key is absent.
- Tests: a new mode `store_app_id` (the option as text and as a number, wrong values, the Steam App ID, the option wins, Steam that starts later, the end of the tries, Steam not running, no SteamID64 in the queue). The fixtures change only by the library version.

## 0.9.0 (2026-11-28)

- Breaking (P-2889): `link_url(url)` is now `get_handoff_url(url)`, and the URL parameter `mana_hid` is now `mana_handoff`. The value format does not change (`<anonymous ID>.<unix seconds>`), and the existing query, fragment, and URL encoding do not change. The SDK has no alias for the old name. The function makes a link to your website that keeps this player. The value holds the current time, so call it when the player clicks (the link works for 10 minutes). Before consent, or without an anonymous ID, the URL is returned unchanged, as before.

## 0.8.0 (2026-11-28)

- Steam Deck detection (P-2882): when the environment variable `SteamDeck` is `1` (Steam sets it on a Steam Deck), every event has `context.app.device` `steam_deck`. `context.app.platform` does not change (`linux` on SteamOS, `windows` on a Deck with Windows). On other devices the key is absent. The SDK reads the variable once in `init()`.
- Tests: a new mode `steam_deck` runs with `SteamDeck=1` and checks the key, and checks that it is absent without the variable. `run-tests.mjs` removes `SteamDeck` from the environment of the other runs, so the fixtures are the same on a Steam Deck.

## 0.7.0 (2026-11-28)

- Breaking: the crash event is now `game_crash` (was `app_crash`), the hang `error_type` is now `game_hang` (was `app_hang`), and `hang_duration_ms` is now `hang_duration_s` in seconds (one decimal, for example `6.2`). The SDK does not send or accept the old names. Events that an older version queued on disk keep their old name.
- Hang detection (P-2833): a watchdog thread sends an `error` with `error_type` `game_hang` (severity `error`, `source` `auto`) when the main thread is stuck for longer than `hang_threshold_seconds` (new option and Project Setting, default `5`; `0` turns it off; other values are clamped to 1 to 60 s). Every hang has `handled` `false` and the message "The main thread was blocked for N s", the same text as the web SDK. The watchdog writes the hang to disk while the game is stuck, so a game that the player kills keeps it: the next launch sends it in the old session (N is the threshold), and `game_crash` gets the new property `hang_message_id`. A hang that ends is sent once, with `hang_duration_s` (seconds, one decimal; N is that duration). `set_consent(false)` and `reset()` also clear the session and the breadcrumbs that the watchdog keeps. No stack: Godot cannot read the main thread stack from another thread. Not counted while the game is unfocused or paused by the OS, in the first 10 frames after `init()`, in an editor run with the debugger on, on web, or on a quiet server build. The usual error limits and `before_send` apply.
- Tests: new modes `hang` (in process) and `hang_launch` / `hang_crash` (a launch that is stuck for good is killed, then the next launch is checked).

## 0.6.0 (2026-11-27)

- `steam_link = true` now waits until the first event batch of the launch was accepted (a 2xx answer), plus 20 seconds, before it links the Steam account. Manalens merges the installs of one Steam account only when the install has its own events before a link. Before, on a first launch the link came before the first events were stored, so that install could not merge. A launch with no accepted batch (offline) makes no automatic link. A `link_steam()` call from the game does not wait, as before. Call it after your first events were sent if you link by hand.
## 0.5.2 (2026-11-27)

- Fix: a crash stack longer than 1024 characters made the collector refuse the whole `app_crash` (`INVALID_EVENT`), so the crash was lost. The stack now keeps the top frames, at most 1024 characters, the collector limit for a property value. Found in a production test of 0.5.1.

## 0.5.1 (2026-11-27)

- Crash stacks: long frame names are no longer masked as `[redacted]`. Frames are cleaned of home folders, URLs, and emails only; a C++ symbol such as `SDL_GetPerformanceFrequency` is code, not a token. The fingerprint now uses the real names. Engine error messages are cleaned as before.

## 0.5.0 (2026-11-27)

- Crash stacks (P-2831): on Windows, macOS, and Linux, `app_crash` now says where the game crashed. At the next launch, the SDK reads the backtrace that Godot's crash handler wrote to the log of the crashed run (the rotated file in `user://logs/`) and adds `stack` (GDScript frames first, then C++ frames), `error_type` (for example `SIGSEGV`), `message`, `fingerprint`, `crash_source` (`godot_log`), and `symbolicated`. The SDK installs no crash handler, never sends the same log twice, reads nothing before consent, and cleans the text as engine errors. Without crash data (a force quit, a power loss, or file logging off), `app_crash` is sent as before. New option `capture_crash_stacks` (default `true`).
- Tests: a new `crash_stack` step crashes the test project for real with `OS.crash()` and checks the next launch.

## 0.4.1 (2026-11-27)

- A `413` response (batch too large) no longer drops the batch (P-2853). The SDK keeps the events in the queue, in the same order, and sends again at once with half the batch (at least 1 event). This is not a failure: no backoff wait, and the failure counter does not change. A `413` for a batch of 1 event drops that event and emits `send_failed(413, 1)`. After a success, the batch size is `flush_at` again. Other status codes keep their handling.
- Docs: the README says why the SDK does not skip sends while the device has no network (P-2853). Godot 4 has no OS reachability API, so the backoff after network errors does not change. No change in behavior.

## 0.4.0 (2026-11-27)

- Breaking: standard names for error and crash events (the same in the Unity, Godot, and Unreal SDKs).
  - The crash event `app_unclean_exit` is now `app_crash`. Its properties (`previous_session_id`, `previous_build`, `previous_app_version`) and the rule that sends it do not change.
  - The `source` property of an `error` event is now `manual` (a `track_error()` call) or `auto` (any automatic capture). The old value `godot_logger` is now `auto`. The engine is in `context.app.engine`.
  - The engine log level of an automatic capture is now `log_type` (`error`, `script`, or `warning`). It was `engine_error_type`.
  - The per-session cap (`max_auto_errors_per_session`) applies to `auto` errors only, as before.

## 0.3.0 (2026-11-27)

- New `traits(traits)` (P-2814): set traits on this player, with or without a player ID. Before `identify()` the traits belong to the anonymous ID of this install. The protected traits `email`, `itch_user_id`, `stripe_customer_id`, and `paddle_customer_id` are not sent (one warning). Calls before consent are merged and sent after consent.
- New `link_steam(ticket)` and the option `steam_link` (P-2815), off by default. With GodotSteam, the SDK asks for a Web API ticket with the identity `manalens` once per launch after consent and posts it to `/v0/link` on the API host (new option `api_endpoint`; default: the `endpoint` with `events.` changed to `api.`). A game can also pass its own ticket bytes. The new `steam_linked(linked, status, code)` signal gives the answer. A refusal is not sent again; a `429` with `Retry-After` of 60 s or less is tried once more, but not after `set_consent(false)` or `reset()` during the wait. Without GodotSteam, the SDK does nothing. Also in **Project Settings > Manalens** under Advanced Settings.
- The shared fixture scenario has a `traits` event.

## 0.2.0 (2026-11-26)

- New option `auto_identify` (P-2513), off by default. With `"steam"`, after consent, the SDK identifies the player once per launch as `steam_<hash>` with the trait `storefront` = `steam`, when the GodotSteam addon is present and Steam is running. The hash is the SHA-256 (hex) of `"<publishable_key>:<SteamID64>"`, so the raw Steam ID is never sent. An `identify()` call from the game wins, and a user ID that the game set is never replaced. Without GodotSteam or Steam, the SDK does nothing. Also in **Project Settings > Manalens** under Advanced Settings.
- Console values (P-2776). New option `platform`: empty (default) detects the platform as before; a console port sets `ps5`, `xbox_series`, `xbox_one`, `switch`, or `switch2`. `storefront` also accepts `psn`, `xbox`, and `nintendo`.

## 0.1.5 (2026-11-26)

- Dedicated server builds (G-2533): a build with the `dedicated_server` feature tag, or a run with the `headless` display server (`--headless`), sends no `game_open`, `session_start`, `session_end`, or `app_unclean_exit`, and does not count as an install. The SDK prints one line that says why. `track()` and `identify()` still work. The new option `track_server_builds` (default `false`, also in **Project Settings > Manalens** under Advanced Settings) sends the automatic events from a server build. New `Manalens.is_server_build()`. Behavior change: a `--headless` run that used to send `game_open` and sessions now sends them only with `track_server_builds`. See the new docs page "Multiplayer and dedicated servers".

## 0.1.4 (2026-11-26)

- Each request sends `sent_at`, the device clock at the time of the send. The collector uses it to correct the event times, so a device clock that is fast or slow no longer gives wrong times or refused events (P-2799).
- The SDK follows `Retry-After` (P-2794). After a retried response (network error, `408`, `429`, `5xx`), it waits at least the `Retry-After` value (seconds or an HTTP date), at most 1 hour. Without the header, the backoff stays as before (2, 4, 8 ... seconds with jitter, at most 5 minutes). The collector sends `Retry-After` with a rate limit `429` and with a `503`, so the SDK no longer retries before the collector is ready.
- Changed: `set_before_send()` now runs on every event (track, identify, error, and the automatic events), not only on errors. The callback gets a copy of the whole event (`type`, `event`, `properties`, `traits`, `user_id`, ...) instead of the error properties; return it (changed or not), or null to drop it. The SDK takes `event`, `properties`, `traits`, and `user_id` from the result. If the result changes or removes `type`, `message_id`, `anonymous_id`, `session_id`, or `context.app`, the original event is sent. Errors pass the error limits first. Update a callback that read `props.message` to read `event.properties.message` (G-2527).
- Privacy: `set_consent(false)` and `reset()` now clear the breadcrumbs (the last event names), the error limits, and the dropped-error count. Event names from before a withdrawal or a sign-out no longer reach a later `error` event. `reset()` sends the old `errors_dropped` in the old `session_end` first (P-2783).
- Privacy: engine and script errors captured on Godot 4.5+ are cleaned before they are queued, with the rules of the Unreal plugin. The home folder and `/Users/<name>`, `/home/<name>`, `X:\Users\<name>` become `~`. URLs lose their user, query, and fragment. Emails become `[email]`. The values after `key`, `token`, `secret`, `password`, and `authorization` with `=` or `:` (also JSON, and quoted values up to the closing quote) and after `bearer`, JWTs, base64 runs of 24 or more characters with `+` or a trailing `=`, and runs of 24 or more letters, digits, `_`, and `-` become `[redacted]`. The fingerprint is computed from the cleaned text. `track_error()` text is not changed (P-2783).

## 0.1.3 (2026-11-26)

- Setup without code (G-2532): **Project > Project Settings > Manalens > General** (publishable_key, endpoint, auto_init, consent_required; app_version, build and storefront under Advanced Settings). With a key and auto_init on, the autoload starts the SDK at the end of the first frame. `init()` called earlier wins, and its options override the settings.
- A **Manalens** dock: the key check (`mana_pk_`, never a secret or API key), **Send test event** (one `manalens_test_event` with build `editor`, straight to the collector, no install and no session) with the result and the collector's reason, and a link to the app.
- `init()` takes no argument to use only the Project Settings values.

## 0.1.2 (2026-11-26)

- Fixed: a focus event after `shutdown()` started a new, empty session. Now a focus event keeps only an open session alive; the next event starts a new one. Same rule as the flush timer in 0.1.1. Found in the `with-unity` example with 0.1.1.

## 0.1.1 (2026-11-26)

- Fixed: a quit added an empty session. While `shutdown()` waited for the last send, the flush timer could fire and start a new session after `session_end`. So each quit counted one extra session with no events. Found in the `with-unity` example run (P-2676).
- Fixed: an install could be lost. `game_open` (with `is_first_open`) and `app_unclean_exit` stayed only in memory until the next save of the queue (a full batch, the flush timer, focus loss, or quit). A first launch with no network that was killed before then lost the install, and the next launch sent `is_first_open` false. Now the queue is written to disk as soon as these events are queued, before any send (P-2773).
- Fixed: the queue file is written to a temporary file and then renamed, as the state file. A crash during a write no longer leaves a cut-off queue.
- Fixed: in a web export, a reload right after a save lost the state. `user://` reaches IndexedDB only a moment after a write, so the next load made a new anonymous ID (10 of 10 tries), and an opt-out followed by an immediate reload started tracking again. Now the state, the queue and the opt-out marker are in the browser's `localStorage`, written at once, under a key with the project's user data folder. A file of 0.1.0 moves to `localStorage` on the first read. Without `localStorage`, `user://` as before (P-2791).
- Fixed: a web export sent `app_unclean_exit` after every reload or closed tab. A browser tab has no quit event, so the SDK does no crash detection on web. The old session still ends at its last activity. Found in the Unity WebGL test (P-2534).
- Fixed: `identify()` did not send the traits. The traits were kept next to the event in the queue, not in the event. Found by the shared request fixtures (`sdks/SPEC.md`).
- Refused events of an accepted batch (`202` with `rejected` above 0, P-2787) are dropped, logged with their reason codes, and reported by `send_failed(202, count)`. `flushed` counts only the stored events.

## 0.1.0 (2026-11-24)

First release.

- `init()`, `track()`, `identify()`, `reset()`, `flush()`, and `shutdown()`.
- `game_open` with `is_first_open` and `first_open_at`; `session_start` and `session_end` with `duration_s`.
- Offline queue on disk (1000 events, 7 days), batches of 20, and retries with backoff.
- Consent mode with `set_consent()`.
- `track_error()`, `set_before_send()`, and automatic engine and script errors on Godot 4.5 and later.
- `link_url()` for the website handoff.
- Event properties and traits: at most 50 keys and 8 KB.
