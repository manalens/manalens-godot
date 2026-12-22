# Manalens for Godot 4

Game analytics for Godot 4 in GDScript. The only native part is a small Android library for the Google Play install referrer. It works on every export target that has `HTTPRequest`: Windows, macOS, Linux, Android, iOS and Web.

It sends events to the Manalens collector (`POST /v0/events`) with your project's **Publishable key** (the `publishable_key` option, sent in the `x-publishable-key` header). The Publishable key is safe to ship in a game build. Never put a Secret key or an API key in a build. Events go in the same envelope as the web SDK, with `context.app` in place of `context.page`. See the [Godot docs](https://docs.manalens.dev/sdks/godot) and the [app events reference](https://docs.manalens.dev/sdks/app-events).

## Install

1. Copy `addons/manalens` into your project's `addons/` folder.
2. Open **Project > Project Settings > Plugins** and enable **Manalens**. This adds the `Manalens` autoload.

## Use

```gdscript
func _ready() -> void:
    Manalens.init({
        "publishable_key": "YOUR_PUBLISHABLE_KEY",
        "endpoint": "https://your-collector.example.com",
        "app_version": "1.4.0",
        "build": "571",
        "storefront": "steam",  # steam, itch, epic, gog, app_store, play, psn, xbox, nintendo, other
    })

func _on_level_completed(level: int, score: int) -> void:
    Manalens.track("level_complete", {"level": level, "score": score})

func _on_signed_in(player_id: String) -> void:
    Manalens.identify(player_id, {"plan": "supporter"})
```

| Function | What it does |
| --- | --- |
| `init(options)` | Starts the SDK. Sends `session_start` and `game_open` (`is_first_open`, `first_open_at`), and `game_updated` when the version or build changed. |
| `track(event, properties)` | Records an event. Property values are String, int, float, bool or null; other values are dropped. |
| `identify(user_id, traits)` | Attaches a player ID (kept on disk) and traits. |
| `traits(traits)` | Sets traits on this player, with or without a player ID. See [Traits](#traits). |
| `link_steam(ticket)` | Verifies the Steam account of this player. See [Verify Steam ownership](#verify-steam-ownership). |
| `link_itch(key)` | Verifies the itch.io account of this player. With no argument, the SDK reads `ITCHIO_API_KEY`. See [itch.io](#itchio). |
| `get_cross_domain_url(url)` | Open your website from the game: `get_cross_domain_url(url)` adds `mn_aid=<link code>`, a new random code. The first browser that opens the link joins this game install (two `alias` events), so reports count one player. Call it when the player clicks: calls in the same 60 seconds share one code. Use it with `OS.shell_open()`. Keeps the query and the fragment, and replaces an old `mn_aid`. Unchanged before consent. |
| `reset()` | Ends the session, forgets the player ID, makes a new anonymous ID and starts a new session. |
| `set_consent(granted)` | Consent mode. `true` starts tracking; `false` deletes the ID, the session and the queue. |
| `track_error(message, options)` | Sends an `error` event. Options: `severity`, `error_type`, `handled`, `stack`, `file`, `line`, `function`, `fingerprint`, `properties`. |
| `set_before_send(callable)` | Gets a copy of each event (track, identify, error, automatic events) before it is queued; return it (changed or not), or null to drop it. See [before_send](#before_send). |
| `flush()` | Sends queued events now. |
| `is_tracking()` | `true` when the SDK records events. `false` before `init()`, when `enabled` is false, and before consent in consent mode. |
| `get_last_send_result()` | The result of the last send, for example `HTTP 202: 12 events stored`. `""` before the first answer. |
| `get_recent_events()` | The JSON of the last 20 queued events (`Array[String]`), oldest first. Sent events stay in the list. `set_consent(false)` clears it. |
| `await shutdown()` | Sends `session_end` and flushes, for at most `quit_timeout_s`. |

Options: `enabled` (true; editor runs send events like a live game, and dev and live data go to the same project; see [Editor runs](#editor-runs)), `publishable_key` and `endpoint` (required), `app_version`, `build`, `editor_build` (`"dev"`: the build label of editor runs; empty: use `build`), `storefront` (empty: `steam` when the SDK finds the Steam API; see below), `store_app_id` (empty: the Steam App ID of the running build, read from GodotSteam; see below), `platform` (empty: detected; set `ps5`, `xbox_series`, `xbox_one`, `switch`, or `switch2` in a console port), `auto_identify` (empty; `"steam"` identifies the player by a salted hash of the Steam ID, see below), `steam_link` (false; `true` verifies the Steam account once per launch, see below), `itch_link` (true: verifies the itch.io account once per launch when the itch.io app gives a key, see below), `api_endpoint` (empty: the `endpoint` with `events.` changed to `api.`; the URL of `link_steam()` and `link_itch()`), `consent_required` (false), `flush_interval_s` (10), `flush_at` (20, also the batch size), `max_queue` (1000), `handle_quit` (true), `quit_timeout_s` (2), `capture_engine_errors` (true, Godot 4.5+), `capture_warnings` (false), `max_auto_errors_per_session` (50), `capture_crash_stacks` (true: on desktop, add the engine's crash backtrace to `game_crash`), `hang_threshold_seconds` (5: send an `game_hang` error when one frame takes longer; `0` turns it off; other values are clamped to 1 to 60), `track_server_builds` (false: a dedicated server or `--headless` build sends no `game_open`, sessions or `game_crash`), `debug` (false).

## before_send

The callback gets the whole event (`type`, `event`, `properties`, `traits`, `user_id`, `message_id`, `anonymous_id`, `session_id`, `context`). The SDK takes `event`, `properties`, `traits`, and `user_id` from the result. If the result changes or removes `type`, `message_id`, `anonymous_id`, `session_id`, or `context.app`, the SDK sends the original event. Errors pass the error limits first.

```gdscript
# Keep 10% of player_jump events (sampling).
Manalens.set_before_send(func(event: Dictionary):
    if event.get("event") == "player_jump" and randf() >= 0.1:
        return null  # drop
    return event)

# Remove personal data from every event (PII scrub).
Manalens.set_before_send(func(event: Dictionary):
    event.properties.erase("email")
    if event.has("traits"):
        event.traits.erase("email")
    if event.get("event") == "error" and String(event.properties.get("message", "")).contains("@"):
        return null  # drop the error
    return event)
```

## How it works

- **Identity:** a random UUID in `user://manalens.cfg` (in a web export: the browser's `localStorage`), kept across launches. `identify()` stores the player ID in the same file.
- **Sessions:** a session continues while the game has focus. After 30 minutes without focus or events, the next activity ends the old session (`session_end` with `duration_s`) and starts a new one. A session left open by a crash is ended at its last activity on the next launch.
- **Queue:** events are batched and sent every 10 seconds, at 20 queued events, on focus loss or pause, and on quit. The queue is saved in `user://manalens_queue.json`, so events survive a crash or an offline session. At most 1000 events are kept, and events older than 7 days are dropped (the collector refuses them). Each event has a `message_id`, so a retry never counts twice.
- **Retry:** a network error or a 5xx, 408 or 429 response keeps the batch and waits about 2, 4, 8 ... seconds with jitter (at most 5 minutes). A 413 (batch too large) keeps the events and sends again at once with half the batch, with no wait; a 413 for a batch of 1 event drops that event (`send_failed(413, 1)`). After a success, the batch size is `flush_at` again. Other 4xx responses drop the batch, because a retry fails again.
- **No network:** the SDK does not check the network before a send. A send without a network fails as a network error and waits as above, so after a long time offline the first send can come up to 5 minutes after the network is back. The Unity and Unreal SDKs skip the send while the engine reports no network (P-2853), but Godot 4 (checked on 4.7.2) has no OS reachability API. `IP.get_local_interfaces()` only lists addresses: virtual adapters (VPN, Hyper-V, Docker) keep an address with no network, and in a web export the browser hides the network interfaces, so the list says nothing about the network. A guess that is wrong in either direction is worse than the backoff, so the SDK keeps the backoff until Godot has such an API.
- **Quit:** with `handle_quit` (default), the SDK handles the window close request: it sends `session_end`, flushes for at most `quit_timeout_s`, then quits. If your game handles the close request itself (for example with a confirmation dialog), set `handle_quit` to false and call `await Manalens.shutdown()` before `get_tree().quit()`.
- **Consent:** with `consent_required: true`, no event is recorded and no ID is written until `set_consent(true)`. The choice is saved, so it applies on the next launch too. `identify()` before consent is sent after consent.
- **Errors:** on Godot 4.5+, `error_logger.gd` (an `OS.add_logger()` logger) collects engine and script errors under a Mutex, and the SDK sends them on the main thread, with `source` `auto` and `log_type` (`error`, `script`, or `warning`). A `track_error()` call has `source` `manual`. Limits: the same fingerprint once a second, 20 errors in 10 seconds, 5 engine errors in one frame and 50 `auto` errors in one session. Dropped errors are counted in `session_end` (`errors_dropped`).
- **Updates:** at launch, after `game_open`, the SDK sends `game_updated` when the `app_version` or `build` is not the one of the last launch. It has `previous_version` and `previous_build`, the values of the last launch (an empty value is left out). The SDK saves the current values in `user://manalens.cfg` at each launch. It is never sent on the first open, before consent, in an editor run, or on a dedicated server build without `track_server_builds`. An editor run does not change the saved values. Like `game_open`, it is written to disk at once.
- **Crashes:** when the last run did not exit normally while the game had focus, the next launch sends `game_crash` in the old session, with `previous_session_id`, `previous_build` and `previous_app_version`. Not on web: a closed or reloaded tab has no quit event.
- **Crash stacks:** on Windows, macOS, and Linux, the SDK reads the backtrace that Godot's crash handler wrote to the log of the crashed run (Godot keeps it as a rotated file in `user://logs/`) and adds it to `game_crash`: `stack` (the GDScript frames first, then the C++ frames, at most 1024 characters: the top frames), `error_type` (for example `SIGSEGV`), `message`, `fingerprint` (crashes with the same top frames are one group), `crash_source` (`godot_log`), and `symbolicated`. The SDK installs no crash handler, reads at most 256 KB from the end of the log, never sends the same log twice, and reads nothing before consent. Home folders, URLs, and emails are removed. Official export templates have no debug symbols, so the C++ frames show addresses only; the GDScript frames always have names. It needs file logging (`debug/file_logging/enable_file_logging.pc`, on by default). Set `capture_crash_stacks` to `false` to turn it off.
- **Hangs:** a watchdog thread checks a heartbeat that the main thread writes once per frame. When one frame takes longer than `hang_threshold_seconds` (5 s), the main thread is stuck: the SDK sends an `error` with `error_type` `game_hang`, severity `error`, and `source` `auto`, once per stuck period. The watchdog writes the hang to `user://manalens_hang.json` while the game is stuck, so it is not lost when the player kills the game. Every hang has `handled` `false` and the message "The main thread was blocked for N s" (as the web SDK). When the game recovers, the hang is sent with `hang_duration_s` (seconds, one decimal, for example `6.2`), and N is that duration. When the game was killed while stuck, the next launch sends the hang in the old session, N is the threshold, and `game_crash` gets `hang_message_id` (the `message_id` of the last hang of that session). Godot cannot read the stack of the main thread from another thread, so a hang has no `stack`. `set_consent(false)` and `reset()` also clear the session and the breadcrumbs that the watchdog keeps, so no hang with old data is saved after them. No hang is counted while the game is unfocused or paused by the OS, in the first 10 frames after `init()`, in a run from the editor with the debugger on (a breakpoint stops the main thread), on web, or on a dedicated server build without `track_server_builds`. Hangs use the same error limits as other automatic errors, and `before_send` can drop them. Set `hang_threshold_seconds` to `0` to turn it off.
- **Context:** `context.app.platform` comes from the `platform` option or else `OS.get_name()` (`other` for an unknown name, such as a console port), `engine` is `godot`, and `app_version`, `build` and `storefront` come from `init()`. On a Steam Deck (Steam sets the environment variable `SteamDeck=1`), `device` is `steam_deck`; `platform` stays `linux` on SteamOS or `windows` on a Deck with Windows. On other devices there is no `device` key. The SDK reads the variable once in `init()`.
- **Device details:** every event has the exact device values that the engine gives, read once in `init()`. `context.screen`: `width` and `height` of the primary screen in pixels (`DisplayServer.screen_get_size()`), `dpi` (`screen_get_dpi()`), and `refresh_rate` in Hz (`screen_get_refresh_rate()`, two decimals). `context.system`: `os_version` (the numeric OS version from `OS.get_version()`: `10.0.22631` on Windows, `14.5.0` on macOS, `17.5.1` on iOS, `14` on Android; on Linux the kernel version without its suffix, `6.5.0` for `6.5.0-41-generic`, read from `/proc/sys/kernel/osrelease` because `OS.get_version()` gives the distribution version there), `cpu` (`OS.get_processor_name()`), `cpu_arch` (`x64`, `x86`, `arm64`, `arm`, or `other`, from `Engine.get_architecture_name()`), `cpu_cores` (`OS.get_processor_count()`), `memory_mb` (`OS.get_memory_info()["physical"]` in MB, rounded), `gpu` (`RenderingServer.get_video_adapter_name()`), `gpu_driver` (the driver version from `OS.get_video_adapter_driver_info()`, Windows and Linux only), `graphics_api` (`d3d12`, `vulkan`, `metal`, `opengl`, `opengles`, `webgl2`, or `other`, from `RenderingServer.get_current_rendering_driver_name()`; the Compatibility renderer is `opengles` on Android and iOS, and a web export is `webgl2`), and `device_model` (`OS.get_model_name()`, on Android and iOS only). `context.app.engine_version` is the Godot version as `major.minor.patch.status` (`4.3.0.stable`). Godot gives no reliable video memory, so there is no `vram_mb`. Control characters in text values become spaces, then the value is trimmed and cut (`cpu` and `gpu` 128 characters, `gpu_driver` and `device_model` 64). A value that the engine does not give (an empty string, 0, or -1, for example in a headless or web build) is left out, and an empty object is left out. A headless build (a dummy renderer) sends no screen, GPU, or graphics API values. `before_send` can read `screen`, `system`, and `app` but cannot change them: the SDK keeps the original values. Privacy: these are device facts only. The SDK sends no serial numbers, no device or hardware IDs, no advertising IDs, and no MAC addresses, and Manalens does not join the values into an ID. There is no switch to turn them off.
- **Storefront:** `context.app.storefront` is the `storefront` option. Without it, when the SDK finds the Steam API (the [GodotSteam](https://godotsteam.com) addon with Steam running, read with the store app ID below), the storefront is `steam`. A value that you set always wins.
- **Store app ID:** `context.app.store_app_id` is the Steam App ID of the running build, as text (for example `"1234560"`). A Steam demo has its own App ID, so Manalens can tell demo players from full game players. With the [GodotSteam](https://godotsteam.com) addon and Steam running, the SDK reads it with `Steam.getAppID()`: no code from your game. If your game starts Steam after the SDK, the SDK tries again for about one minute; events before that have no key. The SDK reads only the App ID from Steam. To set it yourself, pass `"store_app_id": "1234560"` (or **Project Settings > Manalens > Store App Id** under Advanced Settings); your value wins. Only 1 to 10 digits are sent; another value is ignored with a warning. Without a value and without Steam there is no key.

## Check that events arrive

The Playground sample shows all of this without code. Paste the Publishable key in **Project Settings > Manalens**, open `addons/manalens/samples/playground/playground.tscn`, and press **F6** (Run Current Scene). Its buttons track an event, track an error, identify a player, reset, grant or revoke consent, and send the queue now. The panel shows `is_tracking()`, the last send result, and the recent events, one line each. The events go to your project like the events of your game.

The dock (**Send test event**) checks the key and the endpoint from the editor. To check the events of a running game, print the three check functions, for example from a debug key:

```gdscript
func _unhandled_input(event: InputEvent) -> void:
    if event.is_action_pressed("debug_manalens"):
        print("tracking: ", Manalens.is_tracking())
        print("last send: ", Manalens.get_last_send_result())
        for json in Manalens.get_recent_events():
            print(json)
```

If `is_tracking()` is `false`, check `enabled` and consent. The last send result shows what the collector did with the last batch: the events it stored, the events it refused and the reason, or a network error. Call `Manalens.flush()` to send the queue now.

## Editor runs

A run from the Godot editor (the `editor` feature tag: Play in the editor, or the editor binary with `--path`) sends events like a live game, and dev and live data go to the same project. Editor runs send `editor_build` (default `"dev"`) as `context.app.build` in place of `build`, so you can filter them out. Set `editor_build` (or **Project Settings > Manalens > Editor Build** under Advanced Settings) to another label, or to empty to send `build`. An exported game always sends `build`. Editor runs send no `game_updated` and do not change the saved version. To send nothing from the editor, pass `"enabled": not OS.has_feature("editor")`.

## Web export

A web export runs in a browser, so its requests carry an `Origin` header. The collector accepts it when the page is on:

- your project domain or a subdomain (for example `play.example.com` for `example.com`);
- a host in **Project settings > Allowed origins**.

itch.io serves HTML5 builds from `html.itch.zone` and `html-classic.itch.zone`. A new project lists `*.itch.zone`, so an itch.io build works with no change. If you removed it, add `*.itch.zone` again (or click **Restore default**). For another portal, add its host (for example `*.crazygames.com`). A page on any other host gets 403. See [Allowed origins](https://docs.manalens.dev/sdks/app-events#allowed-origins).

## Android install referrer

On Android, the SDK reads the Google Play Install Referrer once per install and sends one `install_referrer` track event with `referrer` (the Play referrer string, for example `utm_source=google-play&utm_medium=organic`, at most 1024 characters), `referrer_click_s`, and `install_begin_s` (unix seconds; left out when Play gives 0). Manalens reads the `utm_` parameters and `gclid` from `referrer`.

- It needs the addon's Android plugin in the build: turn on **Use Gradle Build** in the Android export preset. With the Manalens plugin enabled, the export adds `addons/manalens/android/manalens-install-referrer.aar` and the `com.android.installreferrer:installreferrer:2.2` library. Without Gradle builds, the plugin is not in the APK and the SDK skips the referrer with no error.
- The SDK asks once at `init()` when the storefront is `play` or not set, and after consent (with `consent_required`, after `set_consent(true)`). The answer comes later; the event goes out then.
- `manalens.cfg` remembers a sent event, and also when Play says that the feature is not supported (or a developer error): the SDK never asks again. When the Play service is unavailable or gives no answer, the SDK asks again at the next launch.
- No advertising ID, no runtime permission, and no prompt. The Play library adds the install-time permission `com.google.android.finsky.permission.BIND_GET_INSTALL_REFERRER_SERVICE` to the manifest, which the player does not see.

## Test

`test_project` in the [manalens-godot](https://github.com/manalens/manalens-godot) repo is a headless test project (the addon folder is a symlink). [CONTRIBUTING.md](https://github.com/manalens/manalens-godot/blob/main/CONTRIBUTING.md) says how to run the tests and make a release.

## Traits

`traits()` sets traits on this player. It needs no player ID: before `identify()`, the traits belong to this install's anonymous ID; after it, to the player. A `null` value clears a trait.

```gdscript
Manalens.traits({"level": 3, "difficulty": "hard", "discord_id": "123456789012345678"})
```

- Values are String, int, float, bool or null. At most 50 keys and 8 KB of JSON.
- The protected traits `email`, `itch_user_id`, `stripe_customer_id` and `paddle_customer_id` are not sent (one warning). Only a server with the secret key can set them.
- Like `identify()`, it waits for consent. Calls before consent are merged and sent then.

## Verify Steam ownership

`link_steam()` links the Steam account that runs the game to this install. Manalens checks a Steam ticket with Steam and reads which of your apps the account owns. The player does not sign in. See [Steam ownership](https://docs.manalens.dev/features/steam-ownership) and the [Link API](https://docs.manalens.dev/api/link).

With [GodotSteam](https://godotsteam.com), set `"steam_link": true` (or **Project Settings > Manalens > Steam Link** under Advanced Settings), or call `link_steam()` with no argument. After consent, once per launch, the SDK calls `Steam.getAuthTicketForWebApi("manalens")`, waits for the `get_ticket_for_web_api` signal, and posts the ticket to `<api_endpoint>/v0/link`. Without GodotSteam, or with Steam closed, it does nothing.

With your own Steam code, make a ticket with the identity `manalens` and pass its bytes:

```gdscript
Manalens.steam_linked.connect(func(linked: bool, status: int, code: String):
    if not linked:
        print("Steam link failed: ", status, " ", code))
Manalens.link_steam(ticket_bytes)
```

- The `steam_linked(linked, status, code)` signal gives the answer. `code` is the API error code (for example `STEAM_TICKET_INVALID` or `STEAM_NOT_CONNECTED`), or `STEAM_TICKET`, `NETWORK_ERROR`, `CONSENT_REQUIRED` or `IDENTITY_CHANGED`.
- A refused ticket is not sent again. After a `429` with `Retry-After` (60 s or less), the SDK tries once more, but not after `set_consent(false)` or `reset()` during the wait.
- Say in your privacy notice that your game sends a Steam ticket to Manalens to confirm ownership.

## itch.io

Manalens can mark players who bought your game on itch.io as owners. The itch.io app gives the game a key for the player's itch.io account. Add `scope = "profile:me"` to the action in the `.itch.toml` file of your game:

```toml
[[actions]]
name = "play"
path = "<your executable>"
scope = "profile:me"
```

Manalens then marks itch.io buyers as owners with no server code.

- The `itch_link` option is `true` by default (**Project Settings > Manalens > Itch Link** under Advanced Settings). When the itch.io app starts the game, it sets the `ITCHIO_API_KEY` environment variable. After consent, once per launch, the SDK posts this key to `<api_endpoint>/v0/link`. Outside the itch.io app the variable is absent, and the SDK does nothing.
- The SDK waits for the first accepted event batch of the launch, plus 20 seconds. Then Manalens has the events of the install before the link.
- To link at a time that you choose, set `"itch_link": false` and call `link_itch()`. With no argument it reads `ITCHIO_API_KEY`. A call before consent waits for `set_consent(true)`. `set_consent(false)` cancels it.
- The `itch_linked(linked, status, code)` signal gives the answer. `code` is the API error code (for example `ITCH_KEY_INVALID` or `ITCH_NOT_CONNECTED`), or `NETWORK_ERROR`, `CONSENT_REQUIRED`, or `IDENTITY_CHANGED`.
- If your studio has no itch.io connection in Manalens, the server answers `409 ITCH_NOT_CONNECTED`. The SDK then stops for this launch with no warning.
- A refused key is not sent again. After a `429` with `Retry-After` (60 s or less), the SDK tries once more.
- The SDK never logs or saves the key, and never puts it in an event. It sends the key only to `<api_endpoint>/v0/link`.
- Say in your privacy notice that your game sends an itch.io key to Manalens to confirm ownership.

## Identify players by Steam ID (opt-in)

Set `"auto_identify": "steam"` (or **Project Settings > Manalens > Auto Identify** under Advanced Settings). After consent, once per launch, the SDK calls `identify("steam_<hash>", {"storefront": "steam"})` when the [GodotSteam](https://godotsteam.com) addon is present and Steam is running. The hash is the SHA-256 (hex) of `"<publishable_key>:<SteamID64>"`. The raw Steam ID is never sent.

- An `identify()` call from your game wins. After it, the SDK does not identify by Steam in that launch, and a later launch keeps the user ID your game set.
- Without GodotSteam, or with Steam closed, the SDK does nothing and logs no error. If your game starts Steam after the SDK, the SDK tries again for about one minute.
- This is pseudonymous, not anonymous. The publishable key ships in your game and Steam IDs are few, so someone can reverse the hash by brute force. The hash keeps the raw ID out of casual view and stops linking one player across projects. A new publishable key gives new user IDs.
- To store the raw Steam ID (for support), call `identify()` yourself.
