extends Node
## Headless SDK test. Arguments after `--`:
##   --endpoint=URL       the collector (required)
##   --publishable-key=KEY  a project publishable key (required)
##   --mode=MODE          offline (default), consent, recovery, errors, cross_domain, session_age, web_reload, install_kill, shutdown_tick, editor_setup, disabled, overflow, optout, corrupt, marker, fixtures, privacy, before_send, server, auto_identify, platform, traits, steam_link, itch_link, batch_413, crash_launch, crash_stack, hang, hang_launch, hang_crash, steam_deck, store_app_id, device_details, install_referrer, game_updated, editor_build, steam_storefront or check_events
##   In a web export, the same arguments come from the page URL (?mode=web_id&endpoint=...&publishable-key=...).
##   --run-id=ID          tag for the events (default: random)
##
## offline:  fresh state; queue events against a dead endpoint, check they are
##           on disk, switch to the real endpoint, flush, shut down.
## consent:  fresh state with consent_required; events before consent are not
##           queued and no ID is stored; then set_consent(true).
## recovery: keeps the ID; plants a session that was left open 2 hours ago (a
##           crash) and checks that init ends it with session_end and sends
##           game_crash.
## errors:   fresh state; track_error, before_send, the dedupe limit and an
##           engine error from push_error (Godot 4.5+ logger).
##
## cross_domain: get_cross_domain_url() before and after consent (mn_aid added,
##           query and fragment kept, an old mn_aid replaced); needs no network.
##
## session_age: a session that is 24 hours old ends and a new one starts; every
##           queued event has a session ID that is not the anonymous ID; the
##           reason of a refusal is read from the response body; properties are
##           trimmed to 50 keys and 8 KB (P-2700). Needs no network.
##
## web_reload: a launch that ends without a quit (a reloaded or closed tab), then
##           a second launch. On web: no game_crash; on windows (the
##           control): one. The old session ends in both. Needs no network.
##
## install_kill: a first launch with no network is killed before any send, tick,
##           focus loss or quit. game_open (is_first_open) is on disk at once,
##           and the next launch, 3 days later, still has it with its original
##           time (P-2773, G-2522). Needs no network.
##
## shutdown_tick: shutdown() waits for a send that never ends while the tick
##           timer fires and the window gets focus. No new session starts
##           after session_end. Needs no network.
##
## editor_setup: Project Settings > Manalens (G-2532). With a key and auto_init
##           the SDK starts by itself at the end of the frame; init() options
##           override the settings; auto_init off starts nothing; the dock's
##           key check; the dock's test event reaches the collector (HTTP 202)
##           when --endpoint is a real collector.
##
## web_id, web_optout, web_after_optout, web_legacy: web export only
##           (scripts/test-godot-web.mjs, P-2791). web_id starts the SDK and
##           prints the anonymous ID at once; the script reloads the page then.
##           web_optout opts out; web_after_optout (the next load) checks that
##           the opt-out is kept. web_legacy: a state file of SDK 0.1.0 moves to
##           localStorage and keeps its anonymous ID.
##
## fixtures: the shared fixture scenario of the delivery contract (the steps of the Unity
##           FixtureTests) with a fixed clock and sequential IDs. The endpoint
##           is the capture server of test_project/run-tests.mjs
##           (pnpm test:godot), which writes or checks the request bodies.
##
## Prints one line `MANALENS_RESULT {json}` and exits 0 on success, 1 on failure.

const OFFLINE_ENDPOINT := "http://127.0.0.1:9"
var _args := {}
var _failures: Array = []


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		var parts := String(arg).trim_prefix("--").split("=", true, 1)
		_args[parts[0]] = parts[1] if parts.size() > 1 else "true"
	if OS.has_feature("web"):
		var search := str(JavaScriptBridge.eval("location.search", true)).trim_prefix("?")
		for part in search.split("&", false):
			var pair := part.split("=", true, 1)
			if pair.size() == 2:
				_args[pair[0].uri_decode()] = pair[1].uri_decode()
	if not _args.has("endpoint") or not _args.has("publishable-key"):
		_finish({"error": "pass -- --endpoint=URL --publishable-key=KEY"})
		return
	var run_id := String(_args.get("run-id", str(randi())))
	var mode := String(_args.get("mode", "offline"))
	var result := {"mode": mode, "run_id": run_id}
	match mode:
		"offline": await _offline(run_id, result)
		"consent": await _consent(run_id, result)
		"recovery": await _recovery(run_id, result)
		"errors": await _errors(run_id, result)
		"cross_domain": await _cross_domain(run_id, result)
		"session_age": await _session_age(run_id, result)
		"web_reload": await _web_reload(run_id, result)
		"install_kill": _install_kill(result)
		"shutdown_tick": await _shutdown_tick(result)
		"editor_setup": await _editor_setup(result)
		"web_id": _web_id(result)
		"web_optout": _web_optout(result)
		"web_after_optout": _web_after_optout(result)
		"web_legacy": _web_legacy(result)
		"disabled": await _disabled(run_id, result)
		"overflow": await _overflow(run_id, result)
		"optout": await _optout(run_id, result)
		"corrupt": await _corrupt(run_id, result)
		"marker": await _marker(run_id, result)
		"fixtures": await _fixtures(run_id, result)
		_: await _more_modes(mode, result)
	_finish(result)


func _options(endpoint: String, consent_required := false) -> Dictionary:
	var options := {
		"endpoint": endpoint,
		"app_version": "0.1.0-test", "build": "godot-test", "storefront": "itch",
		"consent_required": consent_required, "flush_interval_s": 1.0,
		"quit_timeout_s": 5.0, "debug": _args.has("debug"),
		"publishable_key": _args["publishable-key"],
	}
	return options


func _offline(run_id: String, result: Dictionary) -> void:
	_fresh()
	var sdk = Manalens
	sdk.init(_options(OFFLINE_ENDPOINT))
	sdk.track("level_start", {"level": 1, "attempt": 1, "run_id": run_id})
	sdk.track("level_complete", {"level": 1, "attempt": 1, "score": 1200, "run_id": run_id})
	sdk.track("resource", {"flow": "source", "currency": "gold", "amount": 25, "item": "chest", "run_id": run_id, "nested": {"dropped": true}})
	sdk.identify("player-%s" % run_id, {"plan": "test"})
	# Wait for two failed sends to the dead endpoint (the second after a backoff).
	if not await _wait_for(func(): return not sdk.is_sending() and sdk._failures >= 2, 10.0):
		_failures.append("no retry while offline")
	sdk._save_queue()
	var queued: int = sdk.get_queue_size()
	result["offline_queued"] = queued
	result["offline_queue_on_disk"] = _queue_on_disk()
	_check(queued >= 6, "expected at least 6 queued events offline, got %d" % queued)
	_check(result.offline_queue_on_disk == queued, "queue file has %d events, memory has %d" % [result.offline_queue_on_disk, queued])
	# Back online.
	sdk.set_endpoint(String(_args["endpoint"]))
	sdk.flush()
	if not await _wait_for(func(): return sdk.get_queue_size() == 0 and not sdk.is_sending(), 15.0):
		_failures.append("queue did not drain online (%d left)" % sdk.get_queue_size())
	sdk.track("test_done", {"run_id": run_id})
	await sdk.shutdown()
	result["after_shutdown_queue"] = sdk.get_queue_size()
	_check(sdk.get_queue_size() == 0, "events left after shutdown")
	result["anonymous_id"] = sdk.get_anonymous_id()


func _consent(run_id: String, result: Dictionary) -> void:
	_fresh()
	var sdk = Manalens
	sdk.init(_options(String(_args["endpoint"]), true))
	sdk.track("before_consent", {"run_id": run_id})
	sdk.identify("consent-%s" % run_id, {})
	result["queued_before_consent"] = sdk.get_queue_size()
	result["id_before_consent"] = sdk.get_anonymous_id()
	_check(sdk.get_queue_size() == 0, "events were queued before consent")
	_check(sdk.get_anonymous_id() == "", "an anonymous ID exists before consent")
	_check(not _stored_anonymous_id(), "an anonymous ID was stored before consent")
	sdk.set_consent(true)
	sdk.track("after_consent", {"run_id": run_id})
	await sdk.shutdown()
	_check(sdk.get_queue_size() == 0, "events left after shutdown")
	result["anonymous_id"] = sdk.get_anonymous_id()


func _cross_domain(_run_id: String, result: Dictionary) -> void:
	_fresh()
	var sdk = Manalens
	sdk.init(_options(OFFLINE_ENDPOINT, true))
	var url := "https://example.com/wiki"
	_check(sdk.get_cross_domain_url(url) == url, "get_cross_domain_url added an ID before consent")
	sdk.set_consent(true)
	var id: String = sdk.get_anonymous_id()
	_check(id != "", "no anonymous ID after consent")
	var queued: int = sdk.get_queue_size()
	var plain: String = sdk.get_cross_domain_url(url)
	var code := plain.get_slice("mn_aid=", 1)
	var aid := "mn_aid=" + code
	_check(code.length() == 36 and code[14] == "8" and code != id, "the link code is not a version 8 UUID: %s" % code)
	_check(sdk.get_queue_size() == queued + 1, "a link must send one event")
	var alias: Dictionary = JSON.parse_string(sdk.get_recent_events()[-1])
	_check(alias.event == "alias" and alias.properties == {"link_id": code} and alias.anonymous_id == id, "alias event: %s" % alias)
	var query: String = sdk.get_cross_domain_url("https://example.com/wiki?page=2")
	var fragment: String = sdk.get_cross_domain_url("https://example.com/wiki#boss")
	var both: String = sdk.get_cross_domain_url("https://example.com/wiki?page=2#boss")
	var replaced: String = sdk.get_cross_domain_url("https://example.com/wiki?mn_aid=old&page=2#boss")
	result["plain"] = plain
	result["query"] = query
	result["fragment"] = fragment
	result["replaced"] = replaced
	_check(plain == url + "?" + aid, "plain link: %s" % plain)
	_check(query == "https://example.com/wiki?page=2&" + aid, "query link: %s" % query)
	_check(fragment == "https://example.com/wiki?" + aid + "#boss", "fragment link: %s" % fragment)
	_check(both == "https://example.com/wiki?page=2&" + aid + "#boss", "query and fragment link: %s" % both)
	_check(replaced == "https://example.com/wiki?page=2&" + aid + "#boss", "replaced link: %s" % replaced)
	_check(sdk.get_queue_size() == queued + 1, "links in the same 60 seconds must share one event")
	sdk._link_code_at -= 60.0
	var later: String = sdk.get_cross_domain_url(url)
	_check(later != plain and sdk.get_queue_size() == queued + 2, "a link after 60 seconds must have a new code and event")
	sdk.reset()
	_check(sdk.get_cross_domain_url(url) != later, "get_cross_domain_url kept the old code after reset()")
	sdk._link_code_at -= 60.0
	sdk.set_before_send(func(_event): return null)
	_check(sdk.get_cross_domain_url(url) == url, "a dropped alias event must leave the URL unchanged")
	sdk.set_before_send(Callable())
	sdk.set_consent(false)
	_check(sdk.get_cross_domain_url(url) == url, "get_cross_domain_url added an ID after opt-out")
	await sdk.shutdown()


## An HTTP date (RFC 9110 IMF-fixdate) for a Unix time.
func _http_date(unix: int) -> String:
	var d := Time.get_datetime_dict_from_unix_time(unix)
	var days := ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
	var months := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
	return "%s, %02d %s %d %02d:%02d:%02d GMT" % [days[d.weekday], d.day, months[d.month - 1], d.year, d.hour, d.minute, d.second]


func _session_age(_run_id: String, result: Dictionary) -> void:
	_fresh()
	var sdk = Manalens
	sdk.init(_options(OFFLINE_ENDPOINT))
	var first: String = sdk.get_session_id()
	# 23 hours old: the same session.
	sdk._session_started_at = sdk._now() - 23.0 * 3600.0
	sdk.track("before_a_day", {})
	_check(sdk.get_session_id() == first, "the session changed before it was 24 hours old")
	# 24 hours old: session_end, then a new session.
	sdk._session_started_at = sdk._now() - 24.0 * 3600.0
	sdk.track("after_a_day", {})
	var second: String = sdk.get_session_id()
	_check(second != first and second != "", "no new session at 24 hours")
	var by_name := {}
	for entry in sdk._queue:
		var event: Dictionary = entry.event
		_check(String(event.get("session_id", "")) != "", "%s has no session_id" % String(event.get("event", event.type)))
		_check(String(event.get("session_id", "")) != String(event.anonymous_id), "%s has the anonymous ID as its session_id" % String(event.get("event", event.type)))
		if not by_name.has(String(event.get("event", ""))):
			by_name[String(event.get("event", ""))] = []
		by_name[String(event.get("event", ""))].append(event)
	_check(by_name.get("session_start", []).size() == 2, "expected 2 session_start events")
	var ends: Array = by_name.get("session_end", [])
	_check(ends.size() == 1 and String(ends[0].session_id) == first, "session_end is not in the first session")
	if ends.size() == 1:
		result["first_session_duration_s"] = int(ends[0].properties.duration_s)
		_check(int(ends[0].properties.duration_s) >= 86400, "the first session is shorter than 24 hours: %d s" % int(ends[0].properties.duration_s))
	_check(String(by_name.get("before_a_day", [{}])[0].get("session_id", "")) == first, "before_a_day is not in the first session")
	_check(String(by_name.get("after_a_day", [{}])[0].get("session_id", "")) == second, "after_a_day is not in the second session")
	# The reason of a refusal, as the collector sends it.
	var body := '{"error":{"code":"INVALID_EVENT","message":"1 of 2 events break the session ID contract. No event of the batch was accepted","refused":[{"index":1,"message_id":"x","code":"SESSION_ID_REQUIRED","message":"m"}]}}'
	var reason: String = sdk._refusal_reason(body.to_utf8_buffer())
	result["refusal_reason"] = reason
	_check(reason.contains("INVALID_EVENT") and reason.contains("SESSION_ID_REQUIRED"), "refusal reason: %s" % reason)
	_check(sdk._refusal_reason("not json".to_utf8_buffer()) == "", "a body that is not JSON gave a reason")
	# P-2794: Retry-After on a retried response (seconds or an HTTP date, at most 1 hour).
	var now := 1800000000.0
	var date_90 := Time.get_datetime_string_from_unix_time(int(now) + 90)
	var http_90 := _http_date(int(now) + 90)
	var retry_cases := [
		[PackedStringArray(["Content-Type: application/json", "Retry-After: 120"]), 120.0],
		[PackedStringArray(["retry-after:  60 "]), 60.0],
		[PackedStringArray(["RETRY-AFTER: 0"]), 0.0],
		[PackedStringArray(["Retry-After: %s" % http_90]), 90.0],
		[PackedStringArray(["Retry-After: %s" % _http_date(int(now) - 1000)]), 0.0],
		[PackedStringArray([]), 0.0],
		[PackedStringArray(["Retry-After: soon"]), 0.0],
		[PackedStringArray(["Retry-After: -5"]), 0.0],
		[PackedStringArray(["Retry-After: 1.5"]), 0.0],
		[PackedStringArray(["Retry-After: %s" % date_90]), 0.0],
		[PackedStringArray(["Retry-After: Wed, 99 Foo 2026 07:28:00 GMT"]), 0.0],
	]
	var parsed_retry := []
	for case in retry_cases:
		var got: float = sdk._parse_retry_after(case[0], now)
		parsed_retry.append(got)
		_check(is_equal_approx(got, float(case[1])), "Retry-After %s: %s, expected %s" % [case[0], got, case[1]])
	result["retry_after_parsed"] = parsed_retry
	# The wait: the backoff, or Retry-After when longer, at most 1 hour.
	_check(is_equal_approx(sdk._retry_wait(1.5, PackedStringArray(["Retry-After: 60"]), now), 60.0), "Retry-After 60 is not followed")
	_check(is_equal_approx(sdk._retry_wait(1.5, PackedStringArray(["Retry-After: 99999"]), now), 3600.0), "Retry-After is not capped at 1 hour")
	_check(is_equal_approx(sdk._retry_wait(1.5, PackedStringArray(["Retry-After: 1"]), now), 1.5), "a short Retry-After cut the backoff")
	_check(is_equal_approx(sdk._retry_wait(1.5, PackedStringArray([]), now), 1.5), "no Retry-After changed the backoff")
	_check(is_equal_approx(sdk._retry_wait(1.5, PackedStringArray(["Retry-After: later"]), now), 1.5), "an invalid Retry-After changed the backoff")
	# P-2787: refused events of an accepted batch.
	var partial := '{"accepted":1,"rejected":2,"errors":[{"index":1,"message_id":null,"code":"INVALID_EVENT","message":"m"},{"index":2,"message_id":null,"code":"SESSION_ID_REQUIRED","message":"m"}]}'
	var refused: Dictionary = sdk._refused_in_accepted(partial.to_utf8_buffer())
	result["refused_in_accepted"] = refused
	_check(int(refused.count) == 2 and String(refused.reason).contains("INVALID_EVENT") and String(refused.reason).contains("SESSION_ID_REQUIRED"), "refused in accepted: %s" % [refused])
	_check(int(sdk._refused_in_accepted('{"accepted":1}'.to_utf8_buffer()).count) == 0, "an older collector body gave refused events")
	_check(int(sdk._refused_in_accepted("not json".to_utf8_buffer()).count) == 0, "a body that is not JSON gave refused events")
	# P-2700: properties are trimmed to 50 keys and 8 KB of JSON.
	var many := {}
	for i in 60:
		many["k%d" % i] = i
	var fitted: Dictionary = sdk._fit(many, "properties")
	result["fit_keys"] = fitted.size()
	_check(fitted.size() == 50 and fitted.has("k49") and not fitted.has("k50"), "expected the first 50 keys, got %d" % fitted.size())
	var big := {}
	for i in 10:
		big["k%d" % i] = "€".repeat(1024)
	fitted = sdk._fit(big, "properties")
	result["fit_big_keys"] = fitted.size()
	_check(fitted.size() == 2 and JSON.stringify(fitted).to_utf8_buffer().size() <= 8192, "expected 2 keys of 3 KB, got %d" % fitted.size())
	_check(sdk._fit({"a": 1}, "properties").size() == 1, "a small object changed")


func _web_reload(_run_id: String, result: Dictionary) -> void:
	for script_path in ["res://web_sdk.gd", "res://fixture_sdk.gd"]:
		_fresh()
		var sdk_script = load(script_path)
		var first = sdk_script.new()
		add_child(first)
		first.init(_fixture_options(OFFLINE_ENDPOINT, {}))
		var session: String = first.get_session_id()
		first.clock += 25.0
		first._on_tick()  # Saves the session; then the tab is reloaded: no quit.
		first._timer.stop()
		first.set_process(false)
		if first._error_logger != null:
			OS.remove_logger(first._error_logger)
			first._error_logger = null
		first._initialized = false
		var second = sdk_script.new()
		second.clock = first.clock + 600.0
		second.next_id = first.next_id
		add_child(second)
		second.init(_fixture_options(OFFLINE_ENDPOINT, {}))
		var platform: String = second._platform()
		var crashes := 0
		var ended := 0
		for entry in second._queue:
			var event: Dictionary = entry.event
			if String(event.get("event", "")) == "game_crash":
				crashes += 1
			if String(event.get("event", "")) == "session_end" and String(event.session_id) == session:
				ended += 1
		result["%s_game_crash" % platform] = crashes
		_check(ended == 1, "%s: the old session did not end" % platform)
		if platform == "web":
			_check(crashes == 0, "web: a reload sent game_crash")
		else:
			_check(crashes == 1, "%s: no game_crash after a launch without a quit" % platform)
		first.queue_free()
		second._timer.stop()
		second.set_process(false)
		if second._error_logger != null:
			OS.remove_logger(second._error_logger)
			second._error_logger = null
		second._initialized = false
		second.queue_free()
	_fresh()


func _install_kill(result: Dictionary) -> void:
	_fresh()
	var sdk_script = load("res://fixture_sdk.gd")
	var first = sdk_script.new()
	add_child(first)
	first.init(_fixture_options(OFFLINE_ENDPOINT, {}))
	var opened: String = first.get_anonymous_id()
	var started: float = first.clock
	# Killed now: no send, no tick, no focus loss, no quit. Only the disk survives.
	_stop(first)
	var on_disk = JSON.parse_string(FileAccess.get_file_as_string("user://manalens_queue.json"))
	var saved := 0
	if typeof(on_disk) == TYPE_ARRAY:
		for entry in on_disk:
			if String(entry.event.get("event", "")) == "game_open" and bool(entry.event.properties.get("is_first_open", false)):
				saved += 1
	result["first_open_on_disk"] = saved
	_check(saved == 1, "game_open with is_first_open is not on disk before any send")
	var second = sdk_script.new()
	second.clock = started + 3 * 86400.0
	second.next_id = first.next_id
	add_child(second)
	second.init(_fixture_options(OFFLINE_ENDPOINT, {}))
	var opens: Array = []
	for entry in second._queue:
		if String(entry.event.get("event", "")) == "game_open":
			opens.append(entry.event)
	result["game_opens"] = opens.size()
	_check(opens.size() == 2, "expected 2 game_open events after the relaunch, got %d" % opens.size())
	if opens.size() == 2:
		_check(bool(opens[0].properties.is_first_open), "the first game_open lost is_first_open")
		_check(String(opens[0].original_timestamp) == "2027-01-15T08:00:00.000Z", "the first game_open has the time %s, not the time it happened" % opens[0].original_timestamp)
		_check(not bool(opens[1].properties.is_first_open), "the second game_open has is_first_open")
		_check(String(opens[0].anonymous_id) == opened and String(opens[1].anonymous_id) == opened, "the anonymous ID changed")
	_stop(second)
	first.queue_free()
	second.queue_free()
	_fresh()


func _shutdown_tick(result: Dictionary) -> void:
	_fresh()
	# A collector that accepts the connection and never answers: the send
	# stays open, so shutdown() waits its full 2.5 s while the 1 s tick fires.
	var server := TCPServer.new()
	_check(server.listen(0, "127.0.0.1") == OK, "could not listen")
	var sdk = load("res://fixture_sdk.gd").new()
	sdk.hold = false
	add_child(sdk)
	sdk.init(_fixture_options("http://127.0.0.1:%d" % server.get_local_port(), {"flush_interval_s": 1.0, "quit_timeout_s": 2.5}))
	# The window gets focus during the shutdown wait.
	get_tree().create_timer(0.5).timeout.connect(func(): sdk.notification(NOTIFICATION_APPLICATION_FOCUS_IN))
	await sdk.shutdown()
	server.stop()
	var names: Array = []
	for entry in sdk._queue:
		names.append(String(entry.event.get("event", entry.event.type)))
	result["queue"] = names
	_check(names.size() > 0 and names[-1] == "session_end", "the queue does not end with session_end: %s" % [names])
	_check(names.count("session_start") == 1, "a tick or a focus event during shutdown() started a new session: %s" % [names])
	_stop(sdk)
	sdk.queue_free()
	_fresh()


func _editor_setup(result: Dictionary) -> void:
	const Settings := preload("res://addons/manalens/settings.gd")
	const TestEvent := preload("res://addons/manalens/test_event.gd")
	var key := String(_args["publishable-key"])
	var endpoint := String(_args["endpoint"])
	var path := Settings.PREFIX
	# Key check of the dock.
	_check(Settings.key_problem("") != "", "an empty key passed")
	_check(Settings.key_problem("mana_sk_" + "a".repeat(51)).contains("secret"), "a secret key passed")
	_check(Settings.key_problem("mana_api_x").contains("API key"), "an API key passed")
	_check(Settings.key_problem("pk_live_x").contains("mana_pk_"), "a key without mana_pk_ passed")
	_check(Settings.key_problem("mana_pk_short").contains("length"), "a short key passed")
	_check(Settings.key_problem("mana_pk_" + "A".repeat(51)) == "", "a well-formed key failed")
	# Auto start from the settings.
	_fresh()
	ProjectSettings.set_setting(path + "publishable_key", "mana_pk_" + "A".repeat(51))
	ProjectSettings.set_setting(path + "endpoint", OFFLINE_ENDPOINT)
	ProjectSettings.set_setting(path + "build", "from-settings")
	ProjectSettings.set_setting(path + "storefront", "itch")
	var auto = load("res://fixture_sdk.gd").new()
	add_child(auto)
	_check(not auto._initialized, "the SDK started before the end of the frame")
	await get_tree().process_frame
	await get_tree().process_frame
	result["auto_started"] = auto._initialized
	_check(auto._initialized and auto._identity_active, "no automatic start with a key in Project Settings")
	_check(String(auto._options.build) == "from-settings" and String(auto._options.storefront) == "itch", "the settings were not used: %s" % [auto._options])
	_stop(auto)
	auto.queue_free()
	# init() before the end of the frame: its options win over the settings.
	_fresh()
	var own = load("res://fixture_sdk.gd").new()
	add_child(own)
	own.init({"build": "from-code"})
	await get_tree().process_frame
	await get_tree().process_frame
	_check(String(own._options.build) == "from-code", "init() options did not override the settings")
	_check(String(own._options.storefront) == "itch", "init() lost the storefront of the settings")
	_stop(own)
	own.queue_free()
	# auto_init off: nothing starts.
	_fresh()
	ProjectSettings.set_setting(path + "auto_init", false)
	var off = load("res://fixture_sdk.gd").new()
	add_child(off)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(not off._initialized, "the SDK started with auto_init off")
	off.queue_free()
	for item in Settings.ITEMS:
		ProjectSettings.set_setting(path + item[0], null)
	_fresh()
	# The dock's test event.
	var body := TestEvent.body({"app_version": "1.0.0", "storefront": "itch"}, TestEvent.uuid(), TestEvent.platform(OS.get_name()), Time.get_unix_time_from_system())
	var event: Dictionary = JSON.parse_string(body).events[0]
	_check(event.event == "manalens_test_event" and event.context.app.build == "editor" and event.context.app.engine == "godot", "test event body: %s" % body)
	if endpoint == OFFLINE_ENDPOINT:
		return
	var http := HTTPRequest.new()
	add_child(http)
	http.request(TestEvent.url(endpoint), TestEvent.headers(key), HTTPClient.METHOD_POST, body)
	var response: Array = await http.request_completed
	var line := TestEvent.describe(response[0], response[1], response[3].get_string_from_utf8())
	result["test_event"] = line
	_check(response[1] == 202 and line.begins_with("Received"), "test event: %s" % line)
	http.request(TestEvent.url(endpoint), TestEvent.headers("mana_pk_" + "B".repeat(51)), HTTPClient.METHOD_POST, body)
	response = await http.request_completed
	result["test_event_bad_key"] = TestEvent.describe(response[0], response[1], response[3].get_string_from_utf8())
	_check(response[1] == 401, "a wrong key got HTTP %d" % response[1])
	http.queue_free()


func _stop(sdk) -> void:
	sdk._timer.stop()
	sdk.set_process(false)
	if sdk._error_logger != null:
		OS.remove_logger(sdk._error_logger)
		sdk._error_logger = null
	sdk._initialized = false


func _web_id(result: Dictionary) -> void:
	var sdk = Manalens
	sdk.init(_options(String(_args["endpoint"])))
	result["anonymous_id"] = sdk.get_anonymous_id()
	result["web_storage"] = sdk._web_storage
	_check(sdk.get_anonymous_id() != "", "web_id: no anonymous ID")


func _web_optout(result: Dictionary) -> void:
	var sdk = Manalens
	sdk.init(_options(String(_args["endpoint"])))
	_check(sdk.get_anonymous_id() != "", "web_optout: no anonymous ID before the opt-out")
	sdk.set_consent(false)
	_check(sdk.get_anonymous_id() == "", "web_optout: the ID is kept after set_consent(false)")
	result["web_storage"] = sdk._web_storage


func _web_after_optout(result: Dictionary) -> void:
	var sdk = Manalens
	sdk.init(_options(String(_args["endpoint"])))
	sdk.track("after_optout", {})
	result["anonymous_id"] = sdk.get_anonymous_id()
	_check(sdk.get_anonymous_id() == "", "web_after_optout: a new anonymous ID after the opt-out")
	_check(sdk.get_queue_size() == 0, "web_after_optout: events queued after the opt-out")


func _web_legacy(result: Dictionary) -> void:
	# SDK 0.1.0 kept the state in user://manalens.cfg (IndexedDB on web).
	var legacy_id := "00000000-0000-4000-8000-000000000791"
	var cfg := ConfigFile.new()
	cfg.set_value("identity", "anonymous_id", legacy_id)
	cfg.set_value("identity", "first_open_at", "2026-11-01T00:00:00.000Z")
	cfg.save("user://manalens.cfg")
	var sdk = Manalens
	sdk.init(_options(String(_args["endpoint"])))
	result["anonymous_id"] = sdk.get_anonymous_id()
	_check(sdk._web_storage, "web_legacy: localStorage is not used")
	_check(sdk.get_anonymous_id() == legacy_id, "web_legacy: the anonymous ID of the file is not kept")
	_check(not FileAccess.file_exists("user://manalens.cfg"), "web_legacy: the file is not removed after the move")


func _recovery(run_id: String, result: Dictionary) -> void:
	var cfg := ConfigFile.new()
	cfg.load("user://manalens.cfg")
	var now := Time.get_unix_time_from_system()
	var planted := "00000000-0000-4000-8000-%012d" % (randi() % 1000000000000)
	cfg.set_value("session", "id", planted)
	cfg.set_value("session", "started_at", now - 3.0 * 3600.0)
	cfg.set_value("session", "last_activity_at", now - 2.0 * 3600.0)
	cfg.save("user://manalens.cfg")
	var sdk = Manalens
	sdk.init(_options(String(_args["endpoint"])))
	_check(sdk.get_session_id() != planted, "the stale session was not rotated")
	sdk.track("after_recovery", {"run_id": run_id})
	await sdk.shutdown()
	_check(sdk.get_queue_size() == 0, "events left after shutdown")
	result["planted_session"] = planted
	result["anonymous_id"] = sdk.get_anonymous_id()


func _errors(run_id: String, result: Dictionary) -> void:
	_fresh()
	var sdk = Manalens
	sdk.init(_options(String(_args["endpoint"])))
	sdk.set_before_send(func(event: Dictionary):
		if event.get("event") == "error" and String(event.properties.message).contains("secret"):
			return null
		event.properties["run_id"] = run_id
		return event)
	sdk.track("level_start", {"level": 3, "run_id": run_id})
	sdk.track_error("Save failed for slot 3", {"error_type": "SaveFailed", "severity": "critical", "handled": false, "properties": {"level": 3}})
	# Same type, numbers differ: same fingerprint within 1 s, so dropped.
	sdk.track_error("Save failed for slot 4", {"error_type": "SaveFailed"})
	sdk.track_error("secret token abc")  # before_send drops it
	var queued_manual: int = sdk.get_queue_size()
	_engine_error()
	_engine_error()  # same place: dropped by the dedupe
	await get_tree().process_frame
	await get_tree().process_frame
	result["engine_capture"] = sdk._error_logger != null
	result["queued_after_engine"] = sdk.get_queue_size() - queued_manual
	_check(sdk._error_logger != null, "no engine logger on Godot %s" % Engine.get_version_info().string)
	_check(result.queued_after_engine == 1, "expected 1 engine error, got %d" % result.queued_after_engine)
	await sdk.shutdown()
	_check(sdk.get_queue_size() == 0, "events left after shutdown")
	result["anonymous_id"] = sdk.get_anonymous_id()


func _engine_error() -> void:
	push_error("Engine boom in wave 7")


## enabled = false: every call is a no-op. No ID, no queue, no files.
func _disabled(run_id: String, result: Dictionary) -> void:
	_fresh()
	var sdk = Manalens
	var options := _options(String(_args["endpoint"]))
	options["enabled"] = false
	sdk.init(options)
	sdk.track("test_disabled", {"run_id": run_id})
	sdk.track_error("should not send", {"error_type": "Disabled"})
	sdk.identify("disabled-player")
	sdk.set_consent(true)
	sdk.flush()
	await get_tree().create_timer(1.5).timeout
	var url := "https://example.com/wiki"
	_check(sdk.get_anonymous_id() == "", "disabled: an anonymous ID was made")
	_check(sdk.get_queue_size() == 0, "disabled: events were queued")
	_check(sdk.get_cross_domain_url(url) == url, "disabled: get_cross_domain_url added an ID")
	_check(not FileAccess.file_exists("user://manalens.cfg"), "disabled: the config file was written")
	_check(not FileAccess.file_exists("user://manalens_queue.json"), "disabled: the queue file was written")


## send_failed(0, n) when the queue is over max_queue.
func _overflow(run_id: String, result: Dictionary) -> void:
	_fresh()
	var sdk = Manalens
	var dropped := [0]
	sdk.send_failed.connect(func(status: int, count: int): if status == 0: dropped[0] += count)
	var options := _options(OFFLINE_ENDPOINT)
	options["flush_at"] = 2
	options["max_queue"] = 2
	sdk.init(options)
	for i in 5:
		sdk.track("overflow_%d" % i, {"run_id": run_id})
	result["dropped"] = dropped[0]
	_check(dropped[0] > 0, "overflow: send_failed was not emitted for dropped events")
	_check(sdk.get_queue_size() <= 2, "overflow: queue is over max_queue")
	_fresh()


## set_consent(false) writes the opt-out marker and clears the ID.
func _optout(run_id: String, result: Dictionary) -> void:
	_fresh()
	var sdk = Manalens
	sdk.init(_options(OFFLINE_ENDPOINT))
	_check(sdk.get_anonymous_id() != "", "optout: no ID before opt-out")
	sdk.set_consent(false)
	sdk.track("after_optout", {"run_id": run_id})
	_check(FileAccess.file_exists("user://manalens_optout"), "optout: the marker was not written")
	_check(sdk.get_anonymous_id() == "", "optout: the ID was kept")
	_check(sdk.get_queue_size() == 0, "optout: events were queued")
	_fresh()


## A config file that exists but cannot be read: record nothing, keep the file.
func _corrupt(run_id: String, result: Dictionary) -> void:
	_fresh()
	var garbage := "[consent\ngranted = fal"
	var file := FileAccess.open("user://manalens.cfg", FileAccess.WRITE)
	file.store_string(garbage)
	file.close()
	var sdk = Manalens
	sdk.init(_options(OFFLINE_ENDPOINT))
	sdk.track("after_corrupt", {"run_id": run_id})
	_check(sdk.get_anonymous_id() == "", "corrupt: an ID was made")
	_check(sdk.get_queue_size() == 0, "corrupt: events were queued")
	_check(FileAccess.get_file_as_string("user://manalens.cfg") == garbage, "corrupt: the config file was overwritten")
	_check(FileAccess.file_exists("user://manalens.cfg.unreadable"), "corrupt: no copy was kept")
	sdk.set_consent(true)
	_check(sdk.get_anonymous_id() != "", "corrupt: set_consent(true) did not start tracking")
	_fresh()


## The opt-out marker wins when the config file is missing.
func _marker(run_id: String, result: Dictionary) -> void:
	_fresh()
	var file := FileAccess.open("user://manalens_optout", FileAccess.WRITE)
	file.store_string("opted out\n")
	file.close()
	var sdk = Manalens
	sdk.init(_options(OFFLINE_ENDPOINT))
	sdk.track("after_marker", {"run_id": run_id})
	_check(sdk.get_anonymous_id() == "", "marker: an ID was made")
	_check(sdk.get_queue_size() == 0, "marker: events were queued")
	_fresh()


## The fixture scenario. Launch 1 plays, identifies, hits an error, then
## crashes (no quit). Launch 2 sends game_crash and session_end of the
## crashed session, then quits cleanly.
func _fixtures(_run_id: String, result: Dictionary) -> void:
	_fresh()
	var fixture_sdk = load("res://fixture_sdk.gd")
	var endpoint := String(_args["endpoint"])
	var first = fixture_sdk.new()
	add_child(first)
	first.init(_fixture_options(endpoint, {"flush_at": 50, "app_version": "1.4.0", "build": "571", "storefront": "steam"}))
	first.track("level_start", {"level": 3, "mode": "story"})
	first.track("resource", {
		"flow": "source", "currency": "gold", "amount": 25, "ratio": 0.75, "float": 0.1,
		"big": 9000000000, "price": 4.99, "boss": false, "note": null, "text": "quote \" slash \\ line\nend",
	})
	first.traits({"difficulty": "hard", "level": 3})
	first.identify("player_42", {"plan": "supporter", "level": 12, "vip": true})
	first.track_error("Save failed for slot 3", {"severity": "critical", "error_type": "SaveFailed", "handled": false, "properties": {"slot": 3}})
	first.clock += 5.0
	push_error("Player.jump: the player node is null")
	await get_tree().process_frame
	await get_tree().process_frame
	_check(first._error_logger != null, "fixtures: no engine logger on Godot %s" % Engine.get_version_info().string)
	first.clock += 10.0
	first._on_tick()  # Saves the session; then the process dies.
	first.hold = false
	first.flush()
	_check(await _wait_for(func(): return not first.is_sending() and first.get_queue_size() == 0, 10.0), "fixtures: launch 1 did not send its queue")
	# The crash: no quit, no exit flag, nothing more on disk.
	first._timer.stop()
	first.set_process(false)
	if first._error_logger != null:
		OS.remove_logger(first._error_logger)
		first._error_logger = null
	first._initialized = false
	var second = fixture_sdk.new()
	second.clock = first.clock + 120.0
	second.next_id = first.next_id
	add_child(second)
	second.init(_fixture_options(endpoint, {"app_version": "1.4.1-beta.2+572", "build": "572", "storefront": "itch"}))
	second.track("level_complete", {"level": 3, "score": 1200})
	second.clock += 42.0
	second.hold = false
	await second.shutdown()
	_check(second.get_queue_size() == 0, "fixtures: launch 2 did not send its queue")
	result["anonymous_id"] = second.get_anonymous_id()
	_fresh()


## Modes added after the fixtures. They are here, below _fixtures(), because
## the fixture stacks hold line numbers of this file.
func _more_modes(mode: String, result: Dictionary) -> void:
	match mode:
		"privacy": await _privacy(result)
		"before_send": _before_send_mode(result)
		"server": _server_mode(result)
		"auto_identify": await _auto_identify_mode(result)
		"platform": _platform_mode(result)
		"traits": await _traits_mode(result)
		"steam_link": await _steam_link_mode(result)
		"itch_link": await _itch_link_mode(result)
		"batch_413": await _batch_413_mode(result)
		"crash_launch": await _crash_launch(result)
		"crash_stack": await _crash_stack_mode(result)
		"hang": await _hang_mode(result)
		"hang_launch": await _hang_launch(result)
		"hang_crash": _hang_crash_mode(result)
		"steam_deck": _steam_deck_mode(result)
		"store_app_id": _store_app_id_mode(result)
		"device_details": _device_details_mode(result)
		"install_referrer": await _install_referrer_mode(result)
		"game_updated": _game_updated_mode(result)
		"editor_build": _editor_build_mode(result)
		"steam_storefront": _steam_storefront_mode(result)
		"check_events": await _check_events_mode(result)
		_: _failures.append("unknown mode %s" % mode)


## server: a dedicated server build (G-2533). `--headless` makes the display
## server "headless", so this run is a server build. Without
## track_server_builds: no game_open, session_start, session_end or
## game_crash, and no install; track() and identify() still work. With
## the option (as in this project's Project Settings): the client events come
## back. Needs no network. pnpm test:godot runs it after the fixtures.
func _server_mode(result: Dictionary) -> void:
	const AUTOMATIC := ["game_open", "session_start", "session_end", "game_crash"]
	result["display_server"] = DisplayServer.get_name()
	_check(Manalens.is_server_build(), "server: a --headless run is not a server build (display server %s)" % DisplayServer.get_name())
	# Off (the default): the init() option wins over the Project Setting.
	_fresh()
	var sdk = load("res://fixture_sdk.gd").new()
	add_child(sdk)
	sdk.init(_fixture_options(OFFLINE_ENDPOINT, {"flush_at": 50, "track_server_builds": false}))
	_check(sdk._server_quiet, "server: the SDK did not see the server build")
	sdk.track("match_end", {"winner": "red"})
	sdk.identify("server-player")
	# A crash: the next launch finds an open session and the queue on disk.
	sdk._save_session()
	sdk._save_queue()
	_stop(sdk)
	sdk.queue_free()
	var again = load("res://fixture_sdk.gd").new()
	add_child(again)
	again.clock += 60.0
	again.next_id = 100
	again.init(_fixture_options(OFFLINE_ENDPOINT, {"flush_at": 50, "track_server_builds": false}))
	again.track("match_end", {"winner": "blue"})
	var quiet := _queued_names(again)
	result["quiet"] = quiet
	for name in AUTOMATIC:
		_check(not quiet.has(name), "server: %s was queued without track_server_builds: %s" % [name, quiet])
	_check(quiet.count("match_end") == 2 and quiet.has("identify"), "server: track() or identify() did not queue: %s" % [quiet])
	_check(again.get_anonymous_id() != "" and again._session_id != "", "server: no anonymous or session ID for track()")
	_stop(again)
	again.queue_free()
	# On: a server build sends the client events.
	_fresh()
	var loud = load("res://fixture_sdk.gd").new()
	add_child(loud)
	loud.init(_fixture_options(OFFLINE_ENDPOINT, {"flush_at": 50, "track_server_builds": true}))
	_check(not loud._server_quiet, "server: track_server_builds did not turn the client events on")
	var names := _queued_names(loud)
	result["tracked"] = names
	_check(names.has("game_open") and names.has("session_start"), "server: no game_open or session_start with track_server_builds: %s" % [names])
	_stop(loud)
	loud.queue_free()
	_fresh()


func _queued_names(sdk) -> Array:
	var names := []
	for item in sdk._queue:
		names.append(String(item.event.get("event", item.event.get("type", ""))))
	return names


## privacy: set_consent(false) and reset() clear the breadcrumbs and the error
## limits; captured engine messages are cleaned (paths, URLs, emails, tokens)
## and track_error() text is not (P-2783). Needs no network. pnpm test:godot
## runs it after the fixtures.
func _privacy(result: Dictionary) -> void:
	_fresh()
	var sdk = load("res://fixture_sdk.gd").new()
	add_child(sdk)
	sdk.init(_fixture_options(OFFLINE_ENDPOINT, {"flush_at": 50}))
	# Consent withdrawn, then given again.
	sdk.track("secret_level")
	sdk.track_error("Save failed")
	sdk.track_error("Save failed")  # the 1-second limit drops it: errors_dropped 1
	sdk.set_consent(false)
	sdk.set_consent(true)
	sdk.track_error("Save failed")
	var error = _last_named(sdk, "error")
	_check(error != null and String(error.properties.get("breadcrumbs", "")) == "session_start,game_open", "privacy: breadcrumbs after consent are %s" % [null if error == null else error.properties.get("breadcrumbs")])
	_check(sdk._errors_dropped == 0, "privacy: errors_dropped kept after the withdrawal")
	# Reset: the old session reports its dropped errors, then the history is cleared.
	sdk.track("secret_level")
	sdk.track_error("Save failed")  # dropped: errors_dropped 1
	sdk.reset()
	var ended = _last_named(sdk, "session_end")
	_check(ended != null and int(ended.properties.get("errors_dropped", 0)) == 1, "privacy: session_end before reset has no errors_dropped 1")
	sdk.track_error("Save failed")
	error = _last_named(sdk, "error")
	_check(error != null and String(error.properties.get("breadcrumbs", "")) == "session_start", "privacy: breadcrumbs after reset are %s" % [null if error == null else error.properties.get("breadcrumbs")])
	# The cleaning rules (the cases of the Unreal test Manalens.Errors.LogMessageCleaning).
	var home := ["/Users/anna/", "/Users/anna/Documents/"]
	var cases := [
		["Failed to open /Users/anna/Saved/x.sav", "Failed to open ~/Saved/x.sav"],
		["at \\Users\\anna\\Saved", "at ~\\Saved"],
		["read /Users/dave/Library/a.ini", "read ~/Library/a.ini"],
		["read /home/bob/game/log.txt", "read ~/game/log.txt"],
		["read C:\\Users\\Carol\\AppData\\x.ini", "read ~\\AppData\\x.ini"],
		["read d:/users/Carol/x.ini", "read ~/x.ini"],
		["GET https://user:pass@api.example.com/v1/items?id=3&sig=abc#frag failed", "GET https://api.example.com/v1/items failed"],
		["connect wss://u@play.example.com?ticket=1", "connect wss://play.example.com"],
		["GET https://api.example.com/v1/items", "GET https://api.example.com/v1/items"],
		["No account for jane.doe+x@mail.example.com.", "No account for [email]."],
		["Actor@Level failed", "Actor@Level failed"],
		["api_key=abc123 token=xyz&secret=s3 PASSWORD=hunter2", "api_key=[redacted] token=[redacted]&secret=[redacted] PASSWORD=[redacted]"],
		["Authorization: Bearer abc.def", "Authorization: [redacted]"],
		["sent bearer xyz.123 to the server", "sent bearer [redacted] to the server"],
		["session ABCDEFGHIJKLMNOPQRSTUV_- expired", "session [redacted] expired"],
		["session ABCDEFGHIJKLMNOPQRSTUVW expired", "session ABCDEFGHIJKLMNOPQRSTUVW expired"],
		["id 6f1c2a3b-4d5e-4f60-8a7b-9c0d1e2f3a4b", "id [redacted]"],
		["Invalid call. Nonexistent function 'jump' in base 'Nil'.", "Invalid call. Nonexistent function 'jump' in base 'Nil'."],
		["password=\"hunter2 two\" and key='a b'", "password=\"[redacted]\" and key='[redacted]'"],
		["{\"token\": \"abc def\", \"api_key\":\"k1\", \"user\": 3}", "{\"token\": \"[redacted]\", \"api_key\":\"[redacted]\", \"user\": 3}"],
		["{\"password\": \"p w\", \"secret\": 42}", "{\"password\": \"[redacted]\", \"secret\": [redacted]}"],
		["token: abc123 password : hunter2", "token: [redacted] password : [redacted]"],
		["\"Authorization\": \"Bearer abc\"", "\"Authorization\": \"[redacted]\""],
		["header token: Bearer abc", "header token: [redacted] [redacted]"],
		["jwt eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.c2ln. failed", "jwt [redacted]. failed"],
		["blob aGVsbG8gd29ybGQgaGVsbG8+d29ybGQ end", "blob [redacted] end"],
		["blob aGVsbG8gd29ybGQgaGVsbG8vd29ybGQ= end", "blob [redacted] end"],
		["load res://levels/boss_room_final/arena.tscn failed", "load res://levels/boss_room_final/arena.tscn failed"],
	]
	for item in cases:
		var cleaned: String = sdk._clean_log_message(item[0], home)
		_check(cleaned == item[1], "privacy: clean(%s) = %s, expected %s" % [item[0], cleaned, item[1]])
	var real_home := OS.get_environment("HOME") if OS.get_environment("HOME") != "" else OS.get_environment("USERPROFILE")
	if real_home != "":
		var real: String = sdk._clean_log_message(real_home.path_join("Saved/a.sav"), sdk._home_dirs())
		_check(real == "~/Saved/a.sav" or real == "~\\Saved/a.sav", "privacy: the real home folder is kept: %s" % real)
	# A captured engine error reaches the queue cleaned; track_error() text does not change.
	push_error("Cannot load /Users/anna/Saved/a.sav for anna@example.com?token=abc")
	await get_tree().process_frame
	await get_tree().process_frame
	error = _last_named(sdk, "error")
	_check(error != null and error.properties.get("source") == "auto", "privacy: the engine error was not captured")
	if error != null:
		_check(String(error.properties.get("log_type", "")) == "error", "privacy: the engine error log_type is %s" % error.properties.get("log_type"))
		_check(String(error.properties.message) == "Cannot load ~/Saved/a.sav for [email]?token=[redacted]", "privacy: the engine message is %s" % error.properties.message)
	sdk.track_error("Mail support@example.com about /Users/anna/x")
	error = _last_named(sdk, "error")
	_check(error != null and String(error.properties.message) == "Mail support@example.com about /Users/anna/x", "privacy: track_error text was changed")
	result["queued"] = sdk.get_queue_size()
	sdk._timer.stop()
	sdk.set_process(false)
	if sdk._error_logger != null:
		OS.remove_logger(sdk._error_logger)
		sdk._error_logger = null
	sdk._initialized = false
	sdk.queue_free()
	_fresh()


## before_send: the hook gets every event (track, identify, the automatic
## events, error), can sample and scrub, and cannot break the envelope
## (G-2527). Needs no network. pnpm test:godot runs it after the fixtures.
func _before_send_mode(result: Dictionary) -> void:
	_fresh()
	var sdk = load("res://fixture_sdk.gd").new()
	add_child(sdk)
	var seen := []
	var state := {"jumps": 0, "mode": "scrub"}
	sdk.set_before_send(func(event: Dictionary):
		seen.append("%s:%s" % [event.type, event.get("event", "")])
		match state.mode:
			"break_id":
				event["message_id"] = "changed"
				event.properties["level"] = 99
				return event
			"break_app":
				event.context.app.erase("platform")
				return event
			"no_anonymous_id":
				event.erase("anonymous_id")
				return event
			"wrong_type":
				return "nope"
			"nested":
				sdk.track("from_the_hook")
				return event
		if event.get("event") == "player_jump":
			state.jumps += 1
			if state.jumps % 10 != 1:
				return null  # keep 1 in 10
		if event.has("properties"):
			event.properties.erase("email")
		if event.has("traits"):
			event.traits.erase("email")
		if event.get("event") == "error" and String(event.properties.get("message", "")).contains("secret"):
			return null
		return event)
	sdk.init(_fixture_options(OFFLINE_ENDPOINT, {"flush_at": 50}))
	_check(seen.has("track:session_start") and seen.has("track:game_open"), "before_send: automatic events skipped the hook: %s" % [seen])
	for index in 20:
		sdk.track("player_jump", {"index": index})
	var jumps: int = sdk._queue.filter(func(entry): return entry.event.get("event") == "player_jump").size()
	_check(jumps == 2, "before_send: sampling kept %d of 20 player_jump, expected 2" % jumps)
	sdk.track("signup", {"email": "ana@example.com", "level": 1})
	var signup = _last_named(sdk, "signup")
	_check(signup != null and not signup.properties.has("email") and signup.properties.get("level") == 1, "before_send: signup was not scrubbed: %s" % [signup])
	sdk.identify("player_42", {"email": "ana@example.com", "plan": "supporter"})
	var identify = sdk._queue.back().event
	_check(identify.type == "identify" and not identify.traits.has("email") and identify.traits.get("plan") == "supporter", "before_send: identify traits were not scrubbed: %s" % [identify])
	# Errors: the limits run first, so a dropped error still counts in them.
	sdk.track_error("a secret value")
	sdk.track_error("a secret value")  # the 1-second limit: errors_dropped 1
	_check(_last_named(sdk, "error") == null, "before_send: the secret error was queued")
	_check(sdk._errors_dropped == 1, "before_send: errors_dropped is %d, expected 1" % sdk._errors_dropped)
	sdk.track_error("kept")
	_check(_last_named(sdk, "error") != null, "before_send: a normal error was dropped")
	var crumbs: String = String(_last_named(sdk, "error").properties.get("breadcrumbs", ""))
	_check(crumbs.count("player_jump") == 2, "before_send: dropped events are in the breadcrumbs: %s" % crumbs)
	# A hook that breaks the envelope: the original event is sent.
	for mode in ["break_id", "break_app", "no_anonymous_id"]:
		state.mode = mode
		var size: int = sdk.get_queue_size()
		sdk.track("level_start", {"level": 3})
		var last: Dictionary = sdk._queue.back().event
		_check(sdk.get_queue_size() == size + 1 and last.get("event") == "level_start" and last.properties.get("level") == 3 and last.message_id != "changed" and last.has("anonymous_id") and last.context.app.has("platform"), "before_send %s: the original event was not sent: %s" % [mode, last])
	state.mode = "wrong_type"
	var before: int = sdk.get_queue_size()
	sdk.track("level_start")
	_check(sdk.get_queue_size() == before, "before_send: a wrong return type did not drop the event")
	state.mode = "nested"
	before = sdk.get_queue_size()
	sdk.track("level_start")
	_check(sdk.get_queue_size() == before + 1 and _last_named(sdk, "from_the_hook") == null, "before_send: an event recorded inside the hook was queued")
	sdk.set_before_send(Callable())
	sdk.track("after_removal", {"email": "kept@example.com"})
	_check(_last_named(sdk, "after_removal") != null and _last_named(sdk, "after_removal").properties.has("email"), "before_send: Callable() did not remove the hook")
	result["queued"] = sdk.get_queue_size()
	sdk._timer.stop()
	sdk.set_process(false)
	if sdk._error_logger != null:
		OS.remove_logger(sdk._error_logger)
		sdk._error_logger = null
	sdk._initialized = false
	sdk.queue_free()
	_fresh()


## auto_identify: the opt-in Steam identify (P-2513) with a fake GodotSteam
## singleton. Needs no network. pnpm test:godot runs it after the fixtures.
func _auto_identify_mode(result: Dictionary) -> void:
	const STEAM_ID := 76561197960287930
	# SHA-256 of "mana_pk_fixture:76561197960287930" (the same in every SDK).
	const EXPECTED := "steam_5995b6bebc38aced1a509474218a3e5fccfe5b3fe26cd3ff82ed1a950b0cffe6"
	var key := String(_args["publishable-key"])
	_check(key == "mana_pk_fixture", "auto_identify: the expected hash needs the key mana_pk_fixture, not %s" % key)
	_check(Manalens.steam_user_id(key, str(STEAM_ID)) == EXPECTED, "auto_identify: wrong hash %s" % Manalens.steam_user_id(key, str(STEAM_ID)))
	var on := {"flush_at": 50, "auto_identify": "steam"}

	# 1. No GodotSteam addon: nothing happens and nothing fails.
	_fresh()
	var plain = await _auto_sdk(on)
	_check(_identifies(plain).is_empty() and plain._user_id == "", "auto_identify: identified without Steam: %s" % [_identifies(plain)])
	_check(plain._auto_identify_tries == 0, "auto_identify: still trying without the addon")
	_stop(plain)
	plain.queue_free()

	var steam = load("res://fake_steam.gd").new()
	steam.steam_id = STEAM_ID
	Engine.register_singleton("Steam", steam)

	# 2. Off by default: Steam is running, but no identify.
	_fresh()
	var off = await _auto_sdk({"flush_at": 50})
	_check(_identifies(off).is_empty(), "auto_identify: identified with the option off")
	_stop(off)
	off.queue_free()

	# 3. On: one identify with the hashed ID and storefront = steam.
	_fresh()
	var sdk = await _auto_sdk(on)
	var sent := _identifies(sdk)
	result["identified"] = sent
	_check(sent.size() == 1 and String(sent[0].get("user_id", "")) == EXPECTED, "auto_identify: expected one identify as %s: %s" % [EXPECTED, sent])
	_check(sent.size() == 1 and sent[0].get("traits", {}) == {"storefront": "steam"}, "auto_identify: wrong traits: %s" % [sent])
	_check(not JSON.stringify(sdk._queue).contains(str(STEAM_ID)), "auto_identify: the raw SteamID64 is in the queue")
	sdk._on_tick()
	_check(_identifies(sdk).size() == 1, "auto_identify: identified twice in one launch")
	_stop(sdk)
	sdk.queue_free()

	# 4. The next launch identifies again (once per launch) as the same user.
	DirAccess.remove_absolute("user://manalens_queue.json")  # keep the saved identity, not the old events
	var next = await _auto_sdk(on)
	_check(_identifies(next).size() == 1 and next._user_id == EXPECTED, "auto_identify: the next launch did not identify once: %s" % [_identifies(next)])
	_stop(next)
	next.queue_free()

	# 5. The game calls identify() right after init(): the game wins.
	_fresh()
	var game = load("res://fixture_sdk.gd").new()
	add_child(game)
	game.init(_fixture_options(OFFLINE_ENDPOINT, on))
	game.identify("player-42")
	await get_tree().process_frame
	await get_tree().process_frame
	game._on_tick()
	var ids := _identifies(game).map(func(event): return String(event.get("user_id", "")))
	_check(ids == ["player-42"] and game._user_id == "player-42", "auto_identify: the game identify did not win: %s" % [ids])
	_stop(game)
	game.queue_free()

	# 6. A user ID that the game set in an earlier launch stays.
	DirAccess.remove_absolute("user://manalens_queue.json")  # keep the saved identity, not the old events
	var later = await _auto_sdk(on)
	_check(_identifies(later).is_empty() and later._user_id == "player-42", "auto_identify: replaced the game's user ID: %s, %s" % [_identifies(later), later._user_id])
	_stop(later)
	later.queue_free()

	# 7. Consent: nothing before set_consent(true), then one identify.
	_fresh()
	var consent = load("res://fixture_sdk.gd").new()
	add_child(consent)
	var with_consent := on.duplicate()
	with_consent["consent_required"] = true
	consent.init(_fixture_options(OFFLINE_ENDPOINT, with_consent))
	await get_tree().process_frame
	consent._on_tick()
	_check(consent._queue.is_empty() and consent._user_id == "", "auto_identify: identified before consent")
	consent.set_consent(true)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(_identifies(consent).size() == 1 and consent._user_id == EXPECTED, "auto_identify: no identify after consent: %s" % [_identifies(consent)])
	_stop(consent)
	consent.queue_free()

	# 8. Steam starts after the SDK (ID 0 at first): a later tick identifies.
	_fresh()
	steam.steam_id = 0
	var slow = await _auto_sdk(on)
	_check(_identifies(slow).is_empty(), "auto_identify: identified with SteamID 0")
	steam.steam_id = STEAM_ID
	slow._on_tick()
	_check(_identifies(slow).size() == 1, "auto_identify: no identify after Steam started")
	_stop(slow)
	slow.queue_free()

	# 9. Steam not running: nothing.
	_fresh()
	steam.running = false
	var closed = await _auto_sdk(on)
	closed._on_tick()
	_check(_identifies(closed).is_empty(), "auto_identify: identified while Steam is not running")
	_stop(closed)
	closed.queue_free()

	# 10. An unknown value is ignored.
	_fresh()
	steam.running = true
	var wrong = await _auto_sdk({"flush_at": 50, "auto_identify": "epic"})
	_check(_identifies(wrong).is_empty() and String(wrong._options.auto_identify) == "", "auto_identify: an unknown value was used")
	_stop(wrong)
	wrong.queue_free()

	Engine.unregister_singleton("Steam")
	steam.free()
	_fresh()


func _auto_sdk(values: Dictionary):
	var sdk = load("res://fixture_sdk.gd").new()
	add_child(sdk)
	sdk.init(_fixture_options(OFFLINE_ENDPOINT, values))
	await get_tree().process_frame
	await get_tree().process_frame
	return sdk


func _identifies(sdk) -> Array:
	var out := []
	for item in sdk._queue:
		if String(item.event.get("type", "")) == "identify":
			out.append(item.event)
	return out


## platform: the `platform` option names a console build; a wrong value falls
## back to the detected platform. Console storefronts are accepted (P-2776).
func _platform_mode(result: Dictionary) -> void:
	var seen := {}
	for platform in ["ps5", "xbox_series", "xbox_one", "switch", "switch2"]:
		_fresh()
		var sdk = load("res://fixture_sdk.gd").new()
		add_child(sdk)
		sdk.init(_fixture_options(OFFLINE_ENDPOINT, {"flush_at": 50, "platform": platform}))
		seen[platform] = sdk._context().app.platform
		_stop(sdk)
		sdk.queue_free()
	result["platforms"] = seen
	for platform in seen:
		_check(seen[platform] == platform, "platform: %s was sent as %s" % [platform, seen[platform]])
	for storefront in ["psn", "xbox", "nintendo"]:
		_fresh()
		var store = load("res://fixture_sdk.gd").new()
		add_child(store)
		store.init(_fixture_options(OFFLINE_ENDPOINT, {"flush_at": 50, "storefront": storefront, "platform": "ps4"}))
		var app: Dictionary = store._context().app
		_check(app.get("storefront", "") == storefront, "platform: storefront %s was dropped" % storefront)
		_check(app.platform == "windows", "platform: the wrong value ps4 was not replaced by the detected platform: %s" % app.platform)
		_stop(store)
		store.queue_free()
	_fresh()


func _last_named(sdk, name: String):
	for index in range(sdk._queue.size() - 1, -1, -1):
		var event: Dictionary = sdk._queue[index].event
		if event.get("event", "") == name:
			return event
	return null


func _fixture_options(endpoint: String, values: Dictionary) -> Dictionary:
	var options := {
		"endpoint": endpoint, "publishable_key": String(_args["publishable-key"]),
		"flush_interval_s": 10.0, "handle_quit": false, "quit_timeout_s": 5.0, "debug": _args.has("debug"),
	}
	options.merge(values, true)
	return options


func _fresh() -> void:
	for path in ["user://manalens_hang.json", "user://manalens.cfg", "user://manalens_queue.json", "user://manalens_queue.json.tmp", "user://manalens_optout", "user://manalens.cfg.unreadable", "user://manalens.cfg.tmp"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)


func _queue_on_disk() -> int:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string("user://manalens_queue.json"))
	return parsed.size() if typeof(parsed) == TYPE_ARRAY else -1


func _stored_anonymous_id() -> bool:
	var cfg := ConfigFile.new()
	return cfg.load("user://manalens.cfg") == OK and String(cfg.get_value("identity", "anonymous_id", "")) != ""


func _wait_for(condition: Callable, seconds: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if condition.call():
			return true
		await get_tree().create_timer(0.1).timeout
	return condition.call()


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failures.append(message)


func _finish(result: Dictionary) -> void:
	result["failures"] = _failures
	result["ok"] = _failures.is_empty() and not result.has("error")
	print("MANALENS_RESULT " + JSON.stringify(result))
	if OS.has_feature("web"):
		return  # A page stays open; the script reloads or closes it.
	get_tree().quit(0 if result.ok else 1)


func _traits_of(sdk) -> Array:
	var out := []
	for item in sdk._queue:
		if String(item.event.get("type", "")) == "traits":
			out.append(item.event)
	return out


## traits: a traits event with the anonymous ID and no user ID; the user ID
## after identify(); protected traits are not sent; it waits for consent
## (P-2814). Needs no network.
func _traits_mode(result: Dictionary) -> void:
	_fresh()
	var sdk = await _auto_sdk({"flush_at": 50})
	sdk.traits({"level": 3, "difficulty": "hard", "note": null})
	var sent := _traits_of(sdk)
	result["traits"] = sent
	_check(sent.size() == 1, "traits: expected one traits event: %s" % [sent])
	if sent.size() == 1:
		var event: Dictionary = sent[0]
		_check(event.traits == {"level": 3, "difficulty": "hard", "note": null}, "traits: wrong traits %s" % [event.traits])
		_check(not event.has("event") and not event.has("user_id"), "traits: an event name or a user ID: %s" % [event])
		_check(event.anonymous_id == sdk.get_anonymous_id() and event.session_id != "" and event.channel == "app", "traits: wrong identity: %s" % [event])
	sdk.traits({"email": "ana@example.com", "itch_user_id": "9", "plan": "pro"})
	sdk.traits({"stripe_customer_id": "cus_1"})
	sent = _traits_of(sdk)
	_check(sent.size() == 2 and sent[1].traits == {"plan": "pro"}, "traits: protected traits were sent: %s" % [sent])
	_check(sdk._warned_protected_traits, "traits: no warning for protected traits")
	_check(not JSON.stringify(sdk._queue).contains("ana@example.com"), "traits: the email is in the queue")
	sdk.traits({})
	_check(_traits_of(sdk).size() == 2, "traits: an empty call was queued")
	sdk.identify("player-7")
	sdk.traits({"level": 4})
	sent = _traits_of(sdk)
	_check(sent.size() == 3 and sent[2].get("user_id", "") == "player-7", "traits: no user ID after identify(): %s" % [sent])
	_stop(sdk)
	sdk.queue_free()

	# Consent: held and merged before consent, sent once after; forgotten after set_consent(false).
	_fresh()
	var consent = await _auto_sdk({"flush_at": 50, "consent_required": true})
	consent.traits({"level": 1, "mode": "easy"})
	consent.traits({"level": 2})
	_check(consent._queue.is_empty(), "traits: queued before consent")
	consent.set_consent(true)
	sent = _traits_of(consent)
	_check(sent.size() == 1 and sent[0].traits == {"level": 2, "mode": "easy"}, "traits: held traits not sent once after consent: %s" % [sent])
	consent.set_consent(false)
	consent.traits({"level": 3})
	consent.reset()
	consent.set_consent(true)
	_check(_traits_of(consent).is_empty(), "traits: traits from before reset() were sent: %s" % [_traits_of(consent)])
	_stop(consent)
	consent.queue_free()
	_fresh()


func _link_sdk(values: Dictionary):
	var sdk = load("res://link_sdk.gd").new()
	add_child(sdk)
	sdk.init(_fixture_options(OFFLINE_ENDPOINT, values))
	await get_tree().process_frame
	await get_tree().process_frame
	return sdk


## The collector accepts a batch (2xx). With steam_link on, the SDK then waits
## STEAM_LINK_DELAY_S: returns that wait as [seconds, callback], or [].
func _accept_batch(sdk) -> Array:
	sdk._on_request_completed(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), "{\"ok\":true}".to_utf8_buffer())
	for wait in sdk.waits:
		if float(wait[0]) == sdk.STEAM_LINK_DELAY_S:
			sdk.waits.erase(wait)
			return wait
	return []


func _limited(seconds: String) -> Array:
	return [HTTPRequest.RESULT_SUCCESS, 429, PackedStringArray(["Retry-After: " + seconds]), "{\"error\":{\"code\":\"RATE_LIMITED\"}}"]


## steam_link: link_steam() and the steam_link option with a stand-in
## GodotSteam and a mocked HTTP layer (P-2815): the ticket identity, the body
## and the URL; once per launch; consent; no retry of a refusal; one retry
## after a 429 with Retry-After, and none when consent or the identity changed
## during the wait. Needs no network.
func _steam_link_mode(result: Dictionary) -> void:
	var ticket_hex := "140000000a0b0c0d0e0f1011121314151617181900".left(40)
	var on := {"flush_at": 50, "steam_link": true}

	# 1. No GodotSteam addon: nothing happens and nothing fails.
	_fresh()
	var plain = await _link_sdk(on)
	plain.link_steam()
	_check(plain.link_requests.is_empty() and plain.linked.is_empty(), "steam_link: a request without Steam")
	_stop(plain)
	plain.queue_free()

	var steam = load("res://fake_steam.gd").new()
	steam.steam_id = 76561197960287930
	Engine.register_singleton("Steam", steam)

	# 2. Off by default: no request.
	_fresh()
	var off = await _link_sdk({"flush_at": 50})
	off._on_tick()
	_check(_accept_batch(off).is_empty(), "steam_link: a wait with the option off")
	off._on_tick()
	_check(off.link_requests.is_empty() and steam.identities.is_empty(), "steam_link: a request with the option off")
	_stop(off)
	off.queue_free()

	# 3. On: no link before the first accepted batch of the launch, then a
	# 20-second wait (the collector stores the events), then one ticket for
	# "manalens", one request with the hex ticket and the anonymous ID.
	_fresh()
	var sdk = await _link_sdk(on)
	sdk._on_tick()
	await get_tree().process_frame
	_check(sdk.link_requests.is_empty() and steam.identities.is_empty(), "steam_link: linked before the first accepted batch")
	sdk._on_request_completed(HTTPRequest.RESULT_CANT_CONNECT, 0, PackedStringArray(), PackedByteArray())
	_check(sdk.waits.is_empty(), "steam_link: a failed batch started the wait")
	var ready := _accept_batch(sdk)
	_check(ready.size() == 2 and float(ready[0]) == 20.0, "steam_link: no 20 s wait after the first accepted batch: %s" % [ready])
	sdk._on_tick()
	_check(sdk.link_requests.is_empty() and steam.identities.is_empty(), "steam_link: linked during the wait")
	_check(_accept_batch(sdk).is_empty(), "steam_link: a second accepted batch started a second wait")
	if ready.size() == 2:
		ready[1].call()
	await get_tree().process_frame
	result["requests"] = sdk.link_requests
	_check(steam.identities == ["manalens"], "steam_link: wrong ticket identity %s" % [steam.identities])
	_check(sdk.link_requests.size() == 1, "steam_link: expected one request: %s" % [sdk.link_requests])
	if sdk.link_requests.size() == 1:
		var request: Dictionary = sdk.link_requests[0]
		_check(request.url == OFFLINE_ENDPOINT + "/v0/link", "steam_link: wrong URL %s" % request.url)
		_check(request.body == {"provider": "steam", "ticket": ticket_hex, "anonymous_id": sdk.get_anonymous_id()}, "steam_link: wrong body %s" % [request.body])
		_check(request.headers.has("x-publishable-key: mana_pk_fixture"), "steam_link: no publishable key header")
	_check(sdk.linked == [[true, 200, ""]], "steam_link: wrong signal %s" % [sdk.linked])
	sdk._on_tick()
	await get_tree().process_frame
	_check(sdk.link_requests.size() == 1 and steam.identities.size() == 1, "steam_link: linked twice in one launch")
	_check(not JSON.stringify(sdk._queue).contains("76561197960287930"), "steam_link: the SteamID64 is in the queue")
	_stop(sdk)
	sdk.queue_free()

	# 4. The URL: events. becomes api.; api_endpoint wins.
	_fresh()
	var urls = await _link_sdk({"flush_at": 50})
	urls._options.endpoint = "https://events.manalens.dev/"
	_check(urls._link_url() == "https://api.manalens.dev/v0/link", "steam_link: wrong API URL %s" % urls._link_url())
	urls._options.api_endpoint = "https://example.com/mana/"
	_check(urls._link_url() == "https://example.com/mana/v0/link", "steam_link: api_endpoint ignored: %s" % urls._link_url())
	_stop(urls)
	urls.queue_free()

	# 5. Consent: nothing before set_consent(true), then one link.
	_fresh()
	steam.identities.clear()
	var with_consent := on.duplicate()
	with_consent["consent_required"] = true
	var consent = await _link_sdk(with_consent)
	consent._on_tick()
	consent.link_steam()
	_check(consent.link_requests.is_empty() and steam.identities.is_empty(), "steam_link: a request before consent")
	consent.set_consent(true)
	await get_tree().process_frame
	await get_tree().process_frame
	# link_steam() before consent is the game's own call: it is sent at consent, with no batch wait.
	_check(consent.link_requests.size() == 1, "steam_link: no request after consent: %s" % [consent.link_requests])
	_stop(consent)
	consent.queue_free()

	# 6. Steam gives no ticket: no request, the signal says STEAM_TICKET.
	_fresh()
	steam.ticket_result = 2
	var failed = await _link_sdk(on)
	var failed_ready := _accept_batch(failed)
	if failed_ready.size() == 2:
		failed_ready[1].call()
	await get_tree().process_frame
	_check(failed.link_requests.is_empty() and failed.linked == [[false, 0, "STEAM_TICKET"]], "steam_link: a failed ticket: %s, %s" % [failed.link_requests, failed.linked])
	steam.ticket_result = 1
	_stop(failed)
	failed.queue_free()

	# 7. The game's own ticket; a 4xx or 5xx is not sent again; a network error returns.
	_fresh()
	var manual = await _link_sdk({"flush_at": 50})
	var bytes := ticket_hex.hex_decode()
	for answer in [[400, "STEAM_TICKET_INVALID"], [401, "UNAUTHORIZED"], [403, "FORBIDDEN"], [409, "STEAM_NOT_CONNECTED"], [502, "STEAM_UNAVAILABLE"], [503, "NOT_CONFIGURED"]]:
		manual.link_requests.clear()
		manual.linked.clear()
		manual.link_responses.append([HTTPRequest.RESULT_SUCCESS, answer[0], PackedStringArray(), "{\"error\":{\"code\":\"%s\"}}" % answer[1]])
		manual.link_steam(bytes)
		_check(manual.link_requests.size() == 1 and manual.waits.is_empty(), "steam_link: HTTP %d was sent again" % answer[0])
		_check(manual.linked == [[false, answer[0], answer[1]]], "steam_link: wrong signal for %d: %s" % [answer[0], manual.linked])
	manual.link_requests.clear()
	manual.linked.clear()
	manual.link_responses.append([HTTPRequest.RESULT_CANT_CONNECT, 0, PackedStringArray(), ""])
	manual.link_steam(bytes)
	_check(manual.link_requests.size() == 1 and manual.linked == [[false, 0, "NETWORK_ERROR"]], "steam_link: network error: %s" % [manual.linked])
	manual.link_steam(PackedByteArray([1, 2, 3]))
	_check(manual.link_requests.size() == 1, "steam_link: a short ticket was sent")

	# 8. A 429 with Retry-After: one more try after the wait, then no loop; over 60 s: no wait.
	manual.link_requests.clear()
	manual.linked.clear()
	manual.link_responses.append_array([_limited("2"), _limited("2")])
	manual.link_steam(bytes)
	_check(manual.waits.size() == 1 and float(manual.waits[0][0]) == 2.0, "steam_link: no Retry-After wait: %s" % [manual.waits])
	manual.link_steam(bytes)  # in flight: ignored
	_check(manual.link_requests.size() == 1, "steam_link: a second call while one waits was sent")
	if manual.waits.size() == 1:
		manual.waits.pop_front()[1].call()
	_check(manual.link_requests.size() == 2 and manual.waits.is_empty(), "steam_link: not one retry: %d requests" % manual.link_requests.size())
	_check(manual.linked == [[false, 429, "RATE_LIMITED"]], "steam_link: wrong 429 signal %s" % [manual.linked])
	manual.link_requests.clear()
	manual.linked.clear()
	manual.link_responses.append(_limited("120"))
	manual.link_steam(bytes)
	_check(manual.link_requests.size() == 1 and manual.waits.is_empty(), "steam_link: waited for a Retry-After over 60 s")

	# 9. Consent withdrawn during the wait: no second request.
	manual.link_requests.clear()
	manual.linked.clear()
	manual.link_responses.append(_limited("2"))
	manual.link_steam(bytes)
	manual.set_consent(false)
	if manual.waits.size() == 1:
		manual.waits.pop_front()[1].call()
	_check(manual.link_requests.size() == 1 and manual.linked == [[false, 0, "CONSENT_REQUIRED"]], "steam_link: sent after set_consent(false): %s" % [manual.linked])
	manual.set_consent(true)

	# 10. reset() during the wait: no second request with the old ID.
	manual.link_requests.clear()
	manual.linked.clear()
	manual.link_responses.append(_limited("2"))
	manual.link_steam(bytes)
	manual.reset()
	if manual.waits.size() == 1:
		manual.waits.pop_front()[1].call()
	_check(manual.link_requests.size() == 1 and manual.linked == [[false, 0, "IDENTITY_CHANGED"]], "steam_link: sent after reset(): %s" % [manual.linked])
	_stop(manual)
	manual.queue_free()

	Engine.unregister_singleton("Steam")
	steam.free()
	_fresh()


## itch_link: link_itch() and the itch_link option with ITCHIO_API_KEY set in
## the process and a mocked HTTP layer (P-2856): the body and the URL; after the
## first accepted batch + 20 s; consent; no request without a valid key; a 409
## stops with no retry; the key is never in an event, the queue or the config.
## Needs no network.
func _itch_link_mode(result: Dictionary) -> void:
	var key := "eyJhbGciOiJIUzI1NiJ9.eyJzY29wZSI6InByb2ZpbGU6bWUifQ.c2lnbmF0dXJlLTEyMzQ1Njc4OTA_-x"
	var env := "ITCHIO_API_KEY"

	# 1. No ITCHIO_API_KEY (outside the itch.io app): no wait, no request.
	OS.unset_environment(env)
	_fresh()
	var absent = await _link_sdk({"flush_at": 50})
	_check(not absent._itch_link_auto, "itch_link: on without ITCHIO_API_KEY")
	_check(_accept_batch(absent).is_empty(), "itch_link: a wait without ITCHIO_API_KEY")
	absent._on_tick()
	absent.link_itch()
	await get_tree().process_frame
	_check(absent.link_requests.is_empty() and absent.itch.is_empty(), "itch_link: a request without ITCHIO_API_KEY: %s" % [absent.link_requests])
	_stop(absent)
	absent.queue_free()

	# 2. An invalid key (too short, or a character outside the set): no request.
	for bad in ["short", "has space in the key 1234567890", "a".repeat(2049)]:
		OS.set_environment(env, bad)
		_fresh()
		var invalid = await _link_sdk({"flush_at": 50})
		_check(not invalid._itch_link_auto, "itch_link: on with an invalid key")
		_check(_accept_batch(invalid).is_empty(), "itch_link: a wait with an invalid key")
		invalid._on_tick()
		await get_tree().process_frame
		_check(invalid.link_requests.is_empty(), "itch_link: an invalid key was sent")
		_stop(invalid)
		invalid.queue_free()

	OS.set_environment(env, key)

	# 3. The option off: no wait, no request.
	_fresh()
	var off = await _link_sdk({"flush_at": 50, "itch_link": false})
	_check(_accept_batch(off).is_empty(), "itch_link: a wait with the option off")
	off._on_tick()
	await get_tree().process_frame
	_check(off.link_requests.is_empty(), "itch_link: a request with the option off")
	_stop(off)
	off.queue_free()

	# 4. On by default: no link before the first accepted batch, then a 20 s
	# wait, then one request with the key and the anonymous ID.
	_fresh()
	var sdk = await _link_sdk({"flush_at": 50, "debug": true})
	sdk._on_tick()
	await get_tree().process_frame
	_check(sdk.link_requests.is_empty(), "itch_link: linked before the first accepted batch")
	var ready := _accept_batch(sdk)
	_check(ready.size() == 2 and float(ready[0]) == 20.0, "itch_link: no 20 s wait after the first accepted batch: %s" % [ready])
	sdk._on_tick()
	_check(sdk.link_requests.is_empty(), "itch_link: linked during the wait")
	sdk.link_responses.append([HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), "{\"linked\":true,\"provider\":\"itch\"}"])
	if ready.size() == 2:
		ready[1].call()
	await get_tree().process_frame
	result["requests"] = sdk.link_requests.size()
	_check(sdk.link_requests.size() == 1, "itch_link: expected one request: %d" % sdk.link_requests.size())
	if sdk.link_requests.size() == 1:
		var request: Dictionary = sdk.link_requests[0]
		_check(request.url == OFFLINE_ENDPOINT + "/v0/link", "itch_link: wrong URL %s" % request.url)
		_check(request.body == {"provider": "itch", "key": key, "anonymous_id": sdk.get_anonymous_id()}, "itch_link: wrong body keys %s" % [request.body.keys()])
		_check(request.headers.has("x-publishable-key: mana_pk_fixture"), "itch_link: no publishable key header")
	_check(sdk.itch == [[true, 200, ""]] and sdk.linked.is_empty(), "itch_link: wrong signals %s %s" % [sdk.itch, sdk.linked])
	sdk._on_tick()
	await get_tree().process_frame
	_check(sdk.link_requests.size() == 1, "itch_link: linked twice in one launch")
	# The key is never in an event, the queue, the recent events or the saved state.
	sdk.track("after_link", {"n": 1})
	var where := {"queue": JSON.stringify(sdk._queue), "recent": JSON.stringify(sdk.get_recent_events()), "config": sdk._cfg.encode_to_text(), "body": sdk._link_body}
	for place in where:
		_check(not String(where[place]).contains(key), "itch_link: the key is in the %s" % place)
	for path in ["user://manalens.cfg", "user://manalens_queue.json"]:
		if FileAccess.file_exists(path):
			_check(not FileAccess.get_file_as_string(path).contains(key), "itch_link: the key is in %s" % path)
	_stop(sdk)
	sdk.queue_free()

	# 5. Consent: nothing before set_consent(true), then a link after the batch wait.
	_fresh()
	var consent = await _link_sdk({"flush_at": 50, "consent_required": true})
	consent._on_tick()
	consent.link_itch()
	await get_tree().process_frame
	_check(consent.link_requests.is_empty(), "itch_link: a request before consent")
	consent.set_consent(true)
	await get_tree().process_frame
	await get_tree().process_frame
	# link_itch() before consent is the game's own call: it is sent at consent, with no batch wait.
	_check(consent.link_requests.size() == 1 and consent.link_requests[0].body.get("provider") == "itch", "itch_link: no request after consent: %d" % consent.link_requests.size())
	_stop(consent)
	consent.queue_free()

	# 6. The option, consent mode: nothing before consent; after it, the batch wait, then the link.
	_fresh()
	var later = await _link_sdk({"flush_at": 50, "consent_required": true})
	later._on_tick()
	await get_tree().process_frame
	_check(later.link_requests.is_empty(), "itch_link: an automatic request before consent")
	later.set_consent(true)
	await get_tree().process_frame
	_check(later.link_requests.is_empty(), "itch_link: an automatic request before the first accepted batch")
	var later_ready := _accept_batch(later)
	if later_ready.size() == 2:
		later_ready[1].call()
	await get_tree().process_frame
	_check(later.link_requests.size() == 1, "itch_link: no automatic request after consent: %d" % later.link_requests.size())
	_stop(later)
	later.queue_free()

	# 7. set_consent(false) cancels a link_itch() that waits for consent.
	_fresh()
	var cancel = await _link_sdk({"flush_at": 50, "consent_required": true, "itch_link": false})
	cancel.link_itch()
	cancel.set_consent(false)
	cancel.set_consent(true)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(cancel.link_requests.is_empty(), "itch_link: sent after set_consent(false)")
	_stop(cancel)
	cancel.queue_free()

	# 8. 409 ITCH_NOT_CONNECTED: one request, no retry, no second try this launch.
	_fresh()
	var refused = await _link_sdk({"flush_at": 50})
	refused.link_responses.append([HTTPRequest.RESULT_SUCCESS, 409, PackedStringArray(["Retry-After: 2"]), "{\"error\":{\"code\":\"ITCH_NOT_CONNECTED\"}}"])
	var refused_ready := _accept_batch(refused)
	if refused_ready.size() == 2:
		refused_ready[1].call()
	await get_tree().process_frame
	for i in 3:
		refused._on_tick()
		await get_tree().process_frame
	_check(refused.link_requests.size() == 1 and refused.waits.is_empty(), "itch_link: 409 was sent again: %d requests, %d waits" % [refused.link_requests.size(), refused.waits.size()])
	_check(refused.itch == [[false, 409, "ITCH_NOT_CONNECTED"]], "itch_link: wrong 409 signal %s" % [refused.itch])
	_stop(refused)
	refused.queue_free()

	# 9. 400 ITCH_KEY_INVALID is not sent again; a 429 with Retry-After is tried once more.
	_fresh()
	var manual = await _link_sdk({"flush_at": 50, "itch_link": false})
	manual.link_responses.append([HTTPRequest.RESULT_SUCCESS, 400, PackedStringArray(), "{\"error\":{\"code\":\"ITCH_KEY_INVALID\"}}"])
	manual.link_itch()
	_check(manual.link_requests.size() == 1 and manual.waits.is_empty() and manual.itch == [[false, 400, "ITCH_KEY_INVALID"]], "itch_link: wrong 400 handling %s" % [manual.itch])
	manual.link_requests.clear()
	manual.itch.clear()
	manual.link_responses.append_array([_limited("2"), [HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), "{\"linked\":true}"]])
	manual.link_itch(key)
	_check(manual.waits.size() == 1 and float(manual.waits[0][0]) == 2.0, "itch_link: no Retry-After wait: %s" % [manual.waits])
	if manual.waits.size() == 1:
		manual.waits.pop_front()[1].call()
	_check(manual.link_requests.size() == 2 and manual.itch == [[true, 200, ""]], "itch_link: not one retry after 429: %s" % [manual.itch])
	manual.link_requests.clear()
	manual.link_itch("bad key")
	_check(manual.link_requests.is_empty(), "itch_link: link_itch() sent an invalid key")
	_stop(manual)
	manual.queue_free()

	# 10. Both links on: the itch.io link waits for the Steam link, then runs.
	var steam = load("res://fake_steam.gd").new()
	steam.steam_id = 76561197960287930
	Engine.register_singleton("Steam", steam)
	_fresh()
	var both = await _link_sdk({"flush_at": 50, "steam_link": true})
	var both_ready := _accept_batch(both)
	if both_ready.size() == 2:
		both_ready[1].call()
	await get_tree().process_frame
	await get_tree().process_frame
	var providers: Array = both.link_requests.map(func(request): return request.body.get("provider"))
	_check(providers == ["steam", "itch"], "itch_link: with steam_link, wrong links %s" % [providers])
	_check(both.linked == [[true, 200, ""]] and both.itch == [[true, 200, ""]], "itch_link: with steam_link, wrong signals %s %s" % [both.linked, both.itch])
	_stop(both)
	both.queue_free()
	Engine.unregister_singleton("Steam")
	steam.free()

	OS.unset_environment(env)
	_fresh()


## A batch SDK with `count` queued track events and nothing sent yet. Returns
## [sdk, message IDs in queue order].
func _batch_sdk(count: int, values: Dictionary) -> Array:
	_fresh()
	var sdk = load("res://batch_sdk.gd").new()
	add_child(sdk)
	sdk.init(_fixture_options(OFFLINE_ENDPOINT, values))
	await get_tree().process_frame
	sdk._queue.clear()
	for i in count:
		sdk.track("batch_event", {"i": i})
	var ids: Array = []
	for entry in sdk._queue:
		ids.append(String(entry.event.message_id))
	return [sdk, ids]


## Send until the queue is empty or `requests` requests were made (at most 30 frames).
func _batch_send(sdk, requests: int) -> void:
	sdk.hold = false
	sdk.flush()
	for _frame in 30:
		if sdk.requests.size() >= requests and not sdk.is_sending():
			break
		await get_tree().process_frame
	await get_tree().process_frame


## batch_413: a 413 splits the batch (P-2853). With a fake transport and a
## fixed clock, so a backoff would stop all later sends. Needs no network.
func _batch_413_mode(result: Dictionary) -> void:
	# 1. 20 queued, 413 then 202 then 202: 20, then 10, then the other 10.
	var made: Array = await _batch_sdk(20, {"flush_at": 20})
	var sdk = made[0]
	var ids: Array = made[1]
	_check(ids.size() == 20, "batch_413: expected 20 queued events, got %d" % ids.size())
	sdk.responses = [413, 202, 202]
	await _batch_send(sdk, 3)
	var sizes: Array = sdk.requests.map(func(request): return request.size())
	result["split_sizes"] = sizes
	_check(sizes == [20, 10, 10], "batch_413: expected requests of 20, 10, 10, got %s" % [sizes])
	if sizes == [20, 10, 10]:
		_check(sdk.requests[0] == ids, "batch_413: the first request is not the queue in order")
		_check(sdk.requests[1] + sdk.requests[2] == ids, "batch_413: the halves are not the same events in the same order")
	_check(sdk.failed.is_empty(), "batch_413: send_failed after a split: %s" % [sdk.failed])
	_check(sdk.get_queue_size() == 0, "batch_413: %d events left" % sdk.get_queue_size())
	_check(sdk._failures == 0 and sdk._backoff_until == 0.0, "batch_413: a 413 split counted as a failure (failures %d, backoff until %s)" % [sdk._failures, sdk._backoff_until])
	# 2. After a success the next batch has the full size again.
	sdk.hold = true
	for i in 20:
		sdk.track("batch_event", {"i": 20 + i})
	await _batch_send(sdk, 4)
	sizes = sdk.requests.map(func(request): return request.size())
	result["after_success_sizes"] = sizes
	_check(sizes.size() == 4 and sizes[3] == 20, "batch_413: the batch after a success is not full size: %s" % [sizes])
	_stop(sdk)
	sdk.queue_free()

	# 3. 1 queued, 413: the event is dropped and send_failed(413, 1) is emitted.
	made = await _batch_sdk(1, {"flush_at": 20})
	var one = made[0]
	one.responses = [413]
	await _batch_send(one, 1)
	result["single_failed"] = one.failed
	_check(one.requests.size() == 1, "batch_413: expected 1 request for 1 event, got %d" % one.requests.size())
	_check(one.failed == [[413, 1]], "batch_413: expected send_failed(413, 1), got %s" % [one.failed])
	_check(one.get_queue_size() == 0, "batch_413: the refused event is still queued")
	_check(one._failures == 0 and one._backoff_until == 0.0, "batch_413: a dropped 413 started a backoff")
	_stop(one)
	one.queue_free()

	# 4. 2 queued, 413, then a batch of 1 after halving, 413, then 202:
	# the first event is dropped, the second is sent.
	made = await _batch_sdk(2, {"flush_at": 20})
	var two = made[0]
	ids = made[1]
	two.responses = [413, 413, 202]
	await _batch_send(two, 3)
	result["halved_to_one"] = two.requests.map(func(request): return request.size())
	_check(two.requests == [ids, [ids[0]], [ids[1]]], "batch_413: halved to 1: wrong requests %s" % [two.requests])
	_check(two.failed == [[413, 1]], "batch_413: halved to 1: expected send_failed(413, 1), got %s" % [two.failed])
	_check(two.get_queue_size() == 0, "batch_413: halved to 1: %d events left" % two.get_queue_size())
	_stop(two)
	two.queue_free()

	# 5. Other codes keep their handling: a 400 drops the whole batch.
	made = await _batch_sdk(4, {"flush_at": 20})
	var bad = made[0]
	bad.responses = [400]
	await _batch_send(bad, 1)
	_check(bad.requests.size() == 1 and bad.failed == [[400, 4]] and bad.get_queue_size() == 0, "batch_413: a 400 did not drop the batch: %s %s" % [bad.requests.size(), bad.failed])
	_stop(bad)
	bad.queue_free()
	_fresh()


## check_events: is_tracking(), get_last_send_result() and get_recent_events()
## (P-3042), with the semantics of IsTracking, LastSendResult and RecentEvents
## in the Unity SDK. With a fake transport. Needs no network.
func _check_events_mode(result: Dictionary) -> void:
	# 1. Before init(): not tracking, no result, no events.
	_fresh()
	var before = load("res://batch_sdk.gd").new()
	add_child(before)
	_check(not before.is_tracking(), "check_events: tracking before init()")
	_check(before.get_last_send_result() == "", "check_events: a send result before init(): %s" % before.get_last_send_result())
	_check(before.get_recent_events().is_empty(), "check_events: recent events before init()")
	before.queue_free()

	# 2. enabled = false: not tracking, and track() adds nothing.
	_fresh()
	var off = load("res://batch_sdk.gd").new()
	add_child(off)
	off.init(_fixture_options(OFFLINE_ENDPOINT, {"enabled": false}))
	off.track("check_event")
	_check(not off.is_tracking(), "check_events: tracking with enabled = false")
	_check(off.get_recent_events().is_empty(), "check_events: recent events with enabled = false")
	off.queue_free()

	# 3. Consent mode: nothing before consent; set_consent(true) starts it.
	_fresh()
	var consent = load("res://batch_sdk.gd").new()
	add_child(consent)
	consent.init(_fixture_options(OFFLINE_ENDPOINT, {"consent_required": true, "flush_at": 50}))
	consent.track("check_event")
	_check(not consent.is_tracking(), "check_events: tracking before consent")
	_check(consent.get_recent_events().is_empty(), "check_events: recent events before consent")
	consent.set_consent(true)
	_check(consent.is_tracking(), "check_events: not tracking after set_consent(true)")
	var names: Array = consent.get_recent_events().map(func(json): return String(JSON.parse_string(json).get("event", "")))
	result["after_consent"] = names
	_check(names.has("game_open") and not names.has("check_event"), "check_events: wrong recent events after consent: %s" % [names])
	_stop(consent)
	consent.queue_free()

	# 4. The last 20 queued events, oldest first, as the JSON of the event.
	var made: Array = await _batch_sdk(25, {"flush_at": 50})
	var sdk = made[0]
	var ids: Array = made[1]
	var answers: Array = []
	sdk.flushed.connect(func(_sent: int, _ok: bool): answers.append(sdk.get_last_send_result()))
	_check(sdk.is_tracking(), "check_events: not tracking after init()")
	_check(sdk.get_last_send_result() == "", "check_events: a send result before the first send: %s" % sdk.get_last_send_result())
	var recent: Array = sdk.get_recent_events()
	var recent_ids: Array = recent.map(func(json): return String(JSON.parse_string(json).message_id))
	_check(recent.size() == 20, "check_events: expected 20 recent events, got %d" % recent.size())
	_check(recent_ids == ids.slice(5), "check_events: the recent events are not the last 20 queued, oldest first")
	var last = JSON.parse_string(recent[-1])
	_check(typeof(last) == TYPE_DICTIONARY and last.get("event") == "batch_event" and last.get("properties", {}).get("i") == 24.0, "check_events: the newest recent event is not the JSON of the last event: %s" % recent[-1])
	recent.clear()
	_check(sdk.get_recent_events().size() == 20, "check_events: get_recent_events() returned the inner array")

	# 5. The text of each answer, as LastSendResult in the Unity SDK.
	sdk.responses = [202]
	await _batch_send(sdk, 1)
	_check(sdk.get_last_send_result() == "HTTP 202: 25 events stored", "check_events: 202: %s" % sdk.get_last_send_result())
	_check(sdk.get_recent_events().size() == 20, "check_events: the recent events were cleared by a send")
	var cases := [
		[202, "{\"accepted\":1,\"rejected\":1,\"errors\":[{\"code\":\"INVALID_EVENT\"}]}", "HTTP 202: 1 events stored, 1 refused (INVALID_EVENT)"],
		[400, "{\"error\":{\"code\":\"INVALID_EVENT\",\"message\":\"bad event\"}}", "HTTP 400 INVALID_EVENT: bad event: 2 events dropped"],
		[503, "", "HTTP 503: kept in the queue, sent again later"],
		[0, "", "network error: kept in the queue, sent again later"],
	]
	for item in cases:
		sdk.hold = true
		sdk._queue.clear()
		sdk._backoff_until = 0.0
		sdk.track("check_event", {"case": item[0]})
		sdk.track("check_event", {"case": item[0]})
		sdk.responses = [item[0]]
		sdk.bodies = [item[1]]
		var before_requests: int = sdk.requests.size()
		await _batch_send(sdk, before_requests + 1)
		_check(sdk.get_last_send_result() == item[2], "check_events: HTTP %d: expected \"%s\", got \"%s\"" % [item[0], item[2], sdk.get_last_send_result()])
	# A 413 for 2 events: the split text, then the answer of the half.
	sdk.hold = true
	sdk._queue.clear()
	sdk._backoff_until = 0.0
	sdk._failures = 0
	sdk.track("check_event")
	sdk.track("check_event")
	answers.clear()
	sdk.responses = [413, 202, 202]
	sdk.bodies = []
	await _batch_send(sdk, sdk.requests.size() + 3)
	result["answers_413"] = answers
	_check(answers.size() == 3 and answers[0] == "HTTP 413: batch of 2 events too large, sent again in batches of 1", "check_events: 413: %s" % [answers])
	_check(sdk.get_last_send_result() == "HTTP 202: 1 events stored", "check_events: after the 413: %s" % sdk.get_last_send_result())

	# 6. reset() keeps the list and tracking; set_consent(false) clears the
	# list and stops tracking, and the last result stays.
	sdk.reset()
	_check(sdk.is_tracking(), "check_events: not tracking after reset()")
	_check(sdk.get_recent_events().size() == 20, "check_events: reset() changed the recent events")
	var text: String = sdk.get_last_send_result()
	sdk.set_consent(false)
	_check(not sdk.is_tracking(), "check_events: tracking after set_consent(false)")
	_check(sdk.get_recent_events().is_empty(), "check_events: set_consent(false) kept %d recent events" % sdk.get_recent_events().size())
	_check(sdk.get_last_send_result() == text, "check_events: set_consent(false) changed the last send result")
	sdk.track("check_event")
	_check(sdk.get_recent_events().is_empty(), "check_events: an event after set_consent(false) is in the list")
	sdk.set_consent(true)
	_check(sdk.is_tracking(), "check_events: not tracking after set_consent(true) again")
	_stop(sdk)
	sdk.queue_free()
	_fresh()


## crash_launch: a real crash. The SDK starts a session, then OS.crash() runs
## the engine crash handler, which writes the backtrace to the log file. The
## run never prints MANALENS_RESULT; run-tests.mjs runs crash_stack next.
func _crash_launch(_result: Dictionary) -> void:
	_fresh()
	Manalens.init(_options(String(_args["endpoint"])))
	Manalens.track("before_crash")
	await get_tree().process_frame
	OS.crash("manalens crash_stack test")


## crash_stack: the launch after crash_launch (P-2831). game_crash has the
## stack from the rotated engine log: the GDScript frame of _crash_launch
## first, a signal name, a fingerprint, and godot_log. The same log is not
## sent again for a later crash, and capture_crash_stacks = false sends
## game_crash without a stack.
func _crash_stack_mode(result: Dictionary) -> void:
	var endpoint := String(_args["endpoint"])
	var sdk = Manalens
	sdk.init(_options(endpoint))
	var props := _crash_props(sdk, "")
	_check(not props.is_empty(), "crash_stack: no game_crash after a real crash")
	var stack := String(props.get("stack", ""))
	result["crash"] = props
	_check(stack.begins_with("[0] _crash_launch (res://main.gd:"), "crash_stack: the top frame is not _crash_launch: %s" % stack.left(200))
	_check(stack.contains("\n[1] "), "crash_stack: no C++ frames after the GDScript frame")
	_check(not stack.contains("[redacted]"), "crash_stack: a frame name was masked as a token: %s" % stack.left(400))
	_check(String(props.get("error_type", "")) in ["SIGTRAP", "SIGILL", "SIGABRT", "crash"], "crash_stack: error_type %s" % props.get("error_type"))
	_check(String(props.get("message", "")).begins_with("Program crashed"), "crash_stack: message %s" % props.get("message"))
	_check(String(props.get("fingerprint", "")).length() == 16, "crash_stack: no fingerprint")
	_check(props.get("crash_source") == "godot_log", "crash_stack: crash_source %s" % props.get("crash_source"))
	_check(props.get("symbolicated") == true, "crash_stack: GDScript frames count as symbolicated")
	_check(stack.length() <= 1024, "crash_stack: stack over 1024 characters (the collector refuses the event)")
	for key in props:
		_check(typeof(props[key]) != TYPE_STRING or String(props[key]).length() <= 1024, "crash_stack: %s is over 1024 characters (the collector refuses the event)" % key)
	await sdk.shutdown()

	# A later crash with no new log: the same log is never sent twice.
	var planted := _plant_open_session(false)
	var again = await _crash_sdk(endpoint, true)
	var later := _crash_props(again, planted)
	_check(not later.is_empty(), "crash_stack: no game_crash for the second crash")
	_check(not later.has("stack"), "crash_stack: the same crash log was sent twice")
	await again.shutdown()
	again.queue_free()

	# capture_crash_stacks = false: game_crash without crash data.
	planted = _plant_open_session(true)
	var off = await _crash_sdk(endpoint, false)
	var plain := _crash_props(off, planted)
	_check(not plain.is_empty(), "crash_stack: no game_crash with capture_crash_stacks off")
	_check(not plain.has("stack") and not plain.has("crash_source"), "crash_stack: capture_crash_stacks = false still read the log")
	await off.shutdown()
	off.queue_free()
	_fresh()


## The properties of the queued game_crash of `previous`, or {}. The session
## that sent it is not `previous`: the next launch sends game_crash.
func _crash_props(sdk, previous: String) -> Dictionary:
	for entry in sdk._queue:
		var event: Dictionary = entry.get("event", {})
		if event.get("event") == "game_crash":
			var props: Dictionary = event.get("properties", {})
			if previous == "" or props.get("previous_session_id") == previous:
				return props
	return {}


## Writes an open session that started an hour ago, as a crash leaves it.
## forget_log: also forget the last crash log read.
func _plant_open_session(forget_log: bool) -> String:
	var cfg := ConfigFile.new()
	cfg.load("user://manalens.cfg")
	var now := Time.get_unix_time_from_system()
	var planted := "00000000-0000-4000-8000-%012d" % (randi() % 1000000000000)
	cfg.set_value("session", "id", planted)
	cfg.set_value("session", "started_at", now - 3600.0)
	cfg.set_value("session", "last_activity_at", now - 60.0)
	cfg.set_value("session", "exited", false)
	cfg.set_value("session", "focused", true)
	if forget_log and cfg.has_section("crash"):
		cfg.erase_section("crash")
	cfg.save("user://manalens.cfg")
	return planted


func _crash_sdk(endpoint: String, capture: bool):
	var sdk = load("res://addons/manalens/manalens.gd").new()
	add_child(sdk)
	var options := _options(endpoint)
	options["capture_crash_stacks"] = capture
	sdk.init(options)
	await get_tree().process_frame
	return sdk


# Hang detection (P-2833) -------------------------------------------------------

## The queued game_hang errors of `sdk`, oldest first.
func _hangs(sdk) -> Array:
	var out := []
	for entry in sdk._queue:
		var event: Dictionary = entry.get("event", {})
		if event.get("event") == "error" and event.get("properties", {}).get("error_type") == "game_hang":
			out.append(event)
	return out


## _stop() and the watchdog thread.
func _stop_hangs(sdk) -> void:
	sdk._stop_hang_watch()
	_stop(sdk)


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


## hang: the main thread is stuck for longer than hang_threshold_seconds. The
## watchdog writes the hang to disk while the main thread is stuck; the main
## thread sends it once when it recovers, with hang_duration_s and no stack. No
## hang in the first frames or while the game is unfocused; 0 turns it off;
## before_send can drop it; a crash later in the session links to it. Needs no
## network.
func _hang_mode(result: Dictionary) -> void:
	_fresh()
	var off = load("res://fixture_sdk.gd").new()
	add_child(off)
	off.init(_fixture_options(OFFLINE_ENDPOINT, {"flush_at": 50, "hang_threshold_seconds": 0}))
	_check(off._hang_thread == null, "hang: hang_threshold_seconds = 0 started the watchdog")
	_stop_hangs(off)
	off.queue_free()
	_fresh()

	# A threshold under 1 s is 1 s, over 60 s is 60 s.
	for pair in [[0.3, 1000], [120.0, 60000], [2.5, 2500]]:
		var clamped = load("res://fixture_sdk.gd").new()
		add_child(clamped)
		clamped.init(_fixture_options(OFFLINE_ENDPOINT, {"flush_at": 50, "hang_threshold_seconds": pair[0]}))
		_check(clamped._hang_threshold_ms == pair[1], "hang: hang_threshold_seconds %s gave %d ms, expected %d" % [pair[0], clamped._hang_threshold_ms, pair[1]])
		_stop_hangs(clamped)
		clamped.queue_free()
		_fresh()

	var sdk = load("res://fixture_sdk.gd").new()
	add_child(sdk)
	sdk._hang_test_threshold_ms = 300  # Tests only: below the 1 s minimum.
	sdk.init(_fixture_options(OFFLINE_ENDPOINT, {"flush_at": 50}))
	_check(sdk._hang_thread != null, "hang: no watchdog thread")
	# A long first frame (a load) is not a hang.
	OS.delay_msec(700)
	await _frames(2)
	_check(_hangs(sdk).is_empty(), "hang: a stall in the first frames after init was sent")
	await _frames(15)

	# Stuck for 1 s: on disk while stuck, sent once when the main thread is back.
	sdk.track("before_hang")
	OS.delay_msec(1000)
	_check(FileAccess.file_exists("user://manalens_hang.json"), "hang: the watchdog did not write the hang while the main thread was stuck")
	await _frames(3)
	var hangs := _hangs(sdk)
	_check(hangs.size() == 1, "hang: expected 1 game_hang for one stuck period, got %d" % hangs.size())
	if hangs.size() >= 1:
		var props: Dictionary = hangs[0].properties
		result["hang"] = props
		_check(props.get("severity") == "error" and props.get("handled") == false and props.get("source") == "auto", "hang: severity, handled or source: %s" % props)
		var duration_s := float(props.get("hang_duration_s", 0.0))
		_check(duration_s >= 0.9 and is_equal_approx(duration_s * 10.0, roundf(duration_s * 10.0)), "hang: hang_duration_s %s (seconds, one decimal)" % props.get("hang_duration_s"))
		var text := "The main thread was blocked for %.1f s" % duration_s
		_check(String(props.get("message", "")) == text, "hang: message %s, expected %s" % [props.get("message"), text])
		_check(not props.has("stack"), "hang: Godot cannot read the main thread stack, but a stack was sent")
		_check(String(props.get("breadcrumbs", "")).contains("before_hang"), "hang: no breadcrumbs")
		_check(String(sdk._cfg.get_value("session", "hang_message_id", "")) == String(hangs[0].message_id), "hang: the session state does not keep the hang's message_id")
	_check(not FileAccess.file_exists("user://manalens_hang.json"), "hang: the saved hang was not removed after the main thread recovered")

	# Unfocused: no hang. Focused again: a hang.
	sdk.notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	await _frames(2)
	OS.delay_msec(800)
	await _frames(2)
	_check(_hangs(sdk).size() == 1, "hang: a stall while unfocused was sent")
	sdk.notification(NOTIFICATION_APPLICATION_FOCUS_IN)
	await _frames(2)
	OS.delay_msec(1200)
	await _frames(2)
	_check(_hangs(sdk).size() == 2, "hang: no game_hang after focus came back (%d)" % _hangs(sdk).size())

	# before_send drops the hang: no link to it.
	var kept := String(sdk._cfg.get_value("session", "hang_message_id", ""))
	sdk.set_before_send(func(event):
		return null if event.get("properties", {}).get("error_type") == "game_hang" else event)
	OS.delay_msec(1200)
	await _frames(2)
	_check(_hangs(sdk).size() == 2, "hang: before_send did not drop game_hang")
	_check(String(sdk._cfg.get_value("session", "hang_message_id", "")) == kept, "hang: a dropped hang changed hang_message_id")
	sdk.set_before_send(Callable())

	# The game crashes later in this session: game_crash links to the last hang.
	var session: String = sdk._session_id
	sdk._save_session()
	sdk._save_queue()
	_stop_hangs(sdk)
	sdk.queue_free()
	var next = load("res://fixture_sdk.gd").new()
	add_child(next)
	next.clock += 60.0
	next.init(_fixture_options(OFFLINE_ENDPOINT, {"flush_at": 50}))
	var crash := _crash_props(next, session)
	_check(String(crash.get("hang_message_id", "")) == kept and kept != "", "hang: game_crash has hang_message_id %s, expected %s" % [crash.get("hang_message_id"), kept])
	_stop_hangs(next)
	next.queue_free()
	_fresh()

	# Consent withdrawal: the watchdog keeps no session or breadcrumbs of the old player.
	var withdrawn = load("res://fixture_sdk.gd").new()
	add_child(withdrawn)
	withdrawn._hang_test_threshold_ms = 300
	withdrawn.init(_fixture_options(OFFLINE_ENDPOINT, {"flush_at": 50}))
	await _frames(15)
	withdrawn.track("before_withdrawal")
	await _frames(2)
	_check(withdrawn._hang_crumbs.contains("before_withdrawal") and withdrawn._hang_session != "", "hang: the watchdog has no breadcrumbs or session before the withdrawal")
	withdrawn.set_consent(false)
	_check(withdrawn._hang_crumbs == "" and withdrawn._hang_session == "", "hang: set_consent(false) left breadcrumbs or a session in the watchdog")
	OS.delay_msec(700)
	_check(not FileAccess.file_exists("user://manalens_hang.json"), "hang: a hang was saved after set_consent(false)")
	await _frames(2)
	_check(_hangs(withdrawn).is_empty(), "hang: an game_hang was queued after set_consent(false)")
	_stop_hangs(withdrawn)
	withdrawn.queue_free()
	_fresh()


## hang_launch: the main thread gets stuck for good; run-tests.mjs kills the
## process (as a player kills a frozen game). Never prints MANALENS_RESULT.
func _hang_launch(_result: Dictionary) -> void:
	_fresh()
	var options := _options(String(_args["endpoint"]))
	options["hang_threshold_seconds"] = 1.0
	Manalens.init(options)
	await _frames(20)
	Manalens.track("before_hang")
	print("MANALENS_HANG_START")
	while true:
		OS.delay_msec(100)


## hang_crash: the launch after hang_launch. The hang that the watchdog saved
## while the game was stuck is sent in the old session (handled false, no
## stack), and game_crash has its message_id as hang_message_id.
func _hang_crash_mode(result: Dictionary) -> void:
	var sdk = Manalens
	sdk.init(_options(String(_args["endpoint"])))
	var hangs := _hangs(sdk)
	var crash := _crash_props(sdk, "")
	result["hang"] = hangs[0].properties if hangs.size() == 1 else {}
	result["crash"] = crash
	_check(hangs.size() == 1, "hang_crash: expected 1 game_hang from the killed launch, got %d" % hangs.size())
	_check(not crash.is_empty(), "hang_crash: no game_crash after the killed launch")
	if hangs.size() == 1 and not crash.is_empty():
		var hang: Dictionary = hangs[0]
		_check(crash.get("hang_message_id") == hang.message_id, "hang_crash: hang_message_id %s is not the hang %s" % [crash.get("hang_message_id"), hang.message_id])
		_check(hang.get("session_id") == crash.get("previous_session_id"), "hang_crash: the hang is not in the old session")
		_check(hang.properties.get("handled") == false and hang.properties.get("severity") == "error", "hang_crash: handled or severity: %s" % hang.properties)
		_check(not hang.properties.has("stack") and not hang.properties.has("hang_duration_s"), "hang_crash: a stack or a duration for a hang that never ended")
		_check(String(hang.properties.get("message", "")) == "The main thread was blocked for 1.0 s", "hang_crash: message %s" % hang.properties.get("message"))
		_check(String(hang.properties.get("breadcrumbs", "")).contains("before_hang"), "hang_crash: no breadcrumbs from the stuck launch")
		_check(hang.context.app.get("build") == "godot-test", "hang_crash: context.app.build %s" % hang.context.app.get("build"))
	_check(not FileAccess.file_exists("user://manalens_hang.json"), "hang_crash: the saved hang was not removed")
	_stop_hangs(sdk)
	_fresh()


## steam_deck: run-tests.mjs starts this mode with SteamDeck=1, as Steam does on
## a Steam Deck. Every event has context.app.device "steam_deck" and the same
## platform. The SDK reads the variable once in init(). Without the variable
## (or with another value), the key is absent. Needs no network.
func _steam_deck_mode(result: Dictionary) -> void:
	_check(OS.get_environment("SteamDeck") == "1", "steam_deck: run-tests.mjs must start this mode with SteamDeck=1")
	_fresh()
	var deck = load("res://fixture_sdk.gd").new()
	add_child(deck)
	deck.init(_fixture_options(OFFLINE_ENDPOINT, {"flush_at": 50}))
	deck.track("deck_event")
	var event = _last_named(deck, "deck_event")
	var app: Dictionary = event.context.app if event != null else {}
	result["deck_app"] = app
	_check(app.get("device", "") == "steam_deck", "steam_deck: context.app.device is %s, not steam_deck" % app.get("device"))
	_check(app.get("platform", "") == "windows", "steam_deck: the platform changed to %s" % app.get("platform"))
	for entry in deck._queue:
		_check(entry.event.context.app.get("device", "") == "steam_deck", "steam_deck: %s has no device" % entry.event.get("event", entry.event.type))
	# Read once at init(): a later change of the variable does not matter.
	OS.unset_environment("SteamDeck")
	_check(deck._context().app.get("device", "") == "steam_deck", "steam_deck: the device was not read once at init()")
	_stop(deck)
	deck.queue_free()
	for value in ["", "0", "true"]:
		if value == "":
			OS.unset_environment("SteamDeck")
		else:
			OS.set_environment("SteamDeck", value)
		_fresh()
		var other = load("res://fixture_sdk.gd").new()
		add_child(other)
		other.init(_fixture_options(OFFLINE_ENDPOINT, {"flush_at": 50}))
		other.track("other_event")
		var sent = _last_named(other, "other_event")
		var other_app: Dictionary = sent.context.app if sent != null else {"device": "no event"}
		_check(not other_app.has("device"), "steam_deck: SteamDeck=%s sent device %s" % [value, other_app.get("device")])
		_stop(other)
		other.queue_free()
	OS.unset_environment("SteamDeck")
	_fresh()


## store_app_id (P-2905): context.app.store_app_id is the store_app_id option,
## or else the Steam App ID from GodotSteam getAppID(). The option wins. Only
## 1 to 10 digits are sent; other values are dropped. Only the App ID is read
## from Steam. Needs no network.
func _store_app_id_mode(result: Dictionary) -> void:
	# 1. No option and no GodotSteam addon: no key, no more tries.
	_check(_app_ids({}) == [""], "store_app_id: a key without an option or Steam")

	# 2. The option, as text or as a number, on every event (game_open first).
	_check(_app_ids({"store_app_id": "1234560"}) == ["1234560"], "store_app_id: the text option was not sent on every event")
	_check(_app_ids({"store_app_id": 1234560}) == ["1234560"], "store_app_id: the number option was not sent")
	_check(_app_ids({"store_app_id": " 480 "}) == ["480"], "store_app_id: spaces around the option were not removed")
	_check(_app_ids({"store_app_id": "1234567890"}) == ["1234567890"], "store_app_id: 10 digits were not sent")

	# 3. Not 1 to 10 digits: dropped.
	for bad in ["12345678901", "12a", "-5", "1.5", "١٢٣", "0x10", -5, 1.5, true]:
		_check(_app_ids({"store_app_id": bad}) == [""], "store_app_id: the value %s was sent" % [bad])
	_check(Manalens.valid_store_app_id("0") and not Manalens.valid_store_app_id(""), "store_app_id: valid_store_app_id is wrong")

	var steam = load("res://fake_steam.gd").new()
	steam.steam_id = 76561197960287930
	steam.app_id = 480
	Engine.register_singleton("Steam", steam)

	# 4. Steam running: the App ID, with no code from the game, and no other Steam data.
	_fresh()
	var auto = _app_id_sdk({})
	result["steam_app"] = _last_named(auto, "app_id_event").context.app
	_check(_queue_app_ids(auto) == ["480"], "store_app_id: the Steam App ID was not sent on every event: %s" % [_queue_app_ids(auto)])
	_check(not JSON.stringify(auto._queue).contains(str(steam.steam_id)), "store_app_id: the SteamID64 is in the queue")
	_stop(auto)
	auto.queue_free()

	# 5. The option wins over Steam.
	_fresh()
	var manual = _app_id_sdk({"store_app_id": "1234560"})
	_check(_queue_app_ids(manual) == ["1234560"], "store_app_id: Steam won over the option: %s" % [_queue_app_ids(manual)])
	_stop(manual)
	manual.queue_free()

	# 6. Steam starts after the SDK (App ID 0 at first): a later tick reads it.
	_fresh()
	steam.app_id = 0
	var slow = _app_id_sdk({})
	_check(_queue_app_ids(slow) == [""], "store_app_id: a key with App ID 0")
	steam.app_id = 480
	slow._on_tick()
	_check(slow._context().app.get("store_app_id", "") == "480", "store_app_id: not read after Steam started")
	_stop(slow)
	slow.queue_free()

	# 7. It stops after AUTO_IDENTIFY_TRIES reads.
	_fresh()
	steam.app_id = 0
	var late = _app_id_sdk({})
	for i in Manalens.AUTO_IDENTIFY_TRIES:
		late._on_tick()
	steam.app_id = 480
	late._on_tick()
	_check(not late._context().app.has("store_app_id"), "store_app_id: read after the tries ran out")
	_stop(late)
	late.queue_free()

	# 8. Steam not running: no key.
	_fresh()
	steam.running = false
	var closed = _app_id_sdk({})
	closed._on_tick()
	_check(_queue_app_ids(closed) == [""], "store_app_id: a key while Steam is not running")
	_stop(closed)
	closed.queue_free()

	Engine.unregister_singleton("Steam")
	steam.free()
	_fresh()


func _app_id_sdk(values: Dictionary):
	var sdk = load("res://fixture_sdk.gd").new()
	add_child(sdk)
	var options := {"flush_at": 50}
	options.merge(values, true)
	sdk.init(_fixture_options(OFFLINE_ENDPOINT, options))
	sdk.track("app_id_event")
	return sdk


## The distinct store_app_id values ("" for none) of the events in the queue.
func _queue_app_ids(sdk) -> Array:
	var out := []
	for entry in sdk._queue:
		var value := String(entry.event.context.app.get("store_app_id", ""))
		if not out.has(value):
			out.append(value)
	return out


## A fresh SDK with these options and no Steam: the store_app_id values it sent.
func _app_ids(values: Dictionary) -> Array:
	_fresh()
	var sdk = _app_id_sdk(values)
	var ids := _queue_app_ids(sdk)
	_check(sdk._queue.size() >= 2, "store_app_id: expected game_open and app_id_event, got %d events" % sdk._queue.size())
	_stop(sdk)
	sdk.queue_free()
	return ids


## device_details (P-2893, P-3029): context.screen, context.system and
## context.app.engine_version on every event, exact values, read once in
## init(), with the collector limits. Needs no network.
func _device_details_mode(result: Dictionary) -> void:
	var Sdk = load("res://addons/manalens/manalens.gd")
	# Cleaning rules: exact values.
	var full: Dictionary = Sdk.device_details({
		"screen_width": 2560, "screen_height": 1440, "dpi": 220, "refresh_rate": 59.9400001,
		"os_name": "macOS", "os_version": "  14.5.0  ", "cpu": " Apple M2 ", "cpu_arch": "arm64",
		"cpu_cores": 8, "memory_bytes": 17179869184, "gpu": " Apple M2 ", "gpu_driver": "",
		"rendering_driver": "metal", "device_model": "Mac14,2",
		"engine_version": {"major": 4, "minor": 5, "patch": 1, "status": "stable"},
	})
	_check(full.screen == {"width": 2560, "height": 1440, "dpi": 220, "refresh_rate": 59.94}, "device_details: screen %s" % [full.screen])
	_check(full.system == {"os_version": "14.5.0", "cpu": "Apple M2", "cpu_arch": "arm64", "cpu_cores": 8, "memory_mb": 16384, "gpu": "Apple M2", "graphics_api": "metal"}, "device_details: system %s" % [full.system])
	_check(full.engine_version == "4.5.1.stable", "device_details: engine_version %s" % full.engine_version)
	_check(typeof(Sdk.device_details({"refresh_rate": 144.0}).screen.refresh_rate) == TYPE_INT, "device_details: a whole refresh_rate is not an integer")
	for case in [[0.0, null], [-1.0, null], [0.994, null], [0.996, 1], [59.999, 60], [143.856, 143.86], [1000.0, 1000], [1000.004, 1000], [1000.01, null], [NAN, null], ["60", null]]:
		var got = Sdk.device_details({"refresh_rate": case[0]}).screen.get("refresh_rate")
		_check(got == case[1], "device_details: refresh_rate %s gave %s, not %s" % [case[0], got, case[1]])
	for case in [[0, null], [1, 1], [10000, 10000], [10001, null], [96.5, null]]:
		_check(Sdk.device_details({"dpi": case[0]}).screen.get("dpi") == case[1], "device_details: dpi %s" % [case[0]])
	var long: Dictionary = Sdk.device_details({"gpu": "g".repeat(300), "cpu": "c".repeat(300), "gpu_driver": "d".repeat(300), "os_name": "Android", "device_model": "m".repeat(300)})
	_check(String(long.system.get("gpu", "")).length() == 128, "device_details: gpu is not cut to 128")
	_check(String(long.system.get("cpu", "")).length() == 128, "device_details: cpu is not cut to 128")
	_check(String(long.system.get("gpu_driver", "")).length() == 64, "device_details: gpu_driver is not cut to 64")
	_check(String(long.system.get("device_model", "")).length() == 64, "device_details: device_model is not cut to 64")
	# Memory: physical bytes to MB, rounded down. Under 1 MB is left out.
	for case in [[17179869184, 16384], [16642998272, 15872], [8053063680, 7680], [1048576, 1], [2097151, 1], [1048575, null], [524288, null], [-1, null], [0, null], [17592186044416, 16777216], [17592186044416 + 1048576, null]]:
		var got = Sdk.device_details({"memory_bytes": case[0]}).system.get("memory_mb")
		_check(got == case[1], "device_details: %s bytes gave memory_mb %s, not %s" % [case[0], got, case[1]])
	# Processors: the exact count, 1 to 1024.
	for case in [[0, null], [-2, null], [1, 1], [12, 12], [13, 13], [1024, 1024], [1025, null], [1.5, null]]:
		_check(Sdk.device_details({"cpu_cores": case[0]}).system.get("cpu_cores") == case[1], "device_details: %s cores" % [case[0]])
	# vram_mb: only from the test hook; 1 to 1048576.
	for case in [[12288, 12288], [0, null], [1048577, null]]:
		_check(Sdk.device_details({"vram_mb": case[0]}).system.get("vram_mb") == case[1], "device_details: vram_mb %s" % [case[0]])
	# Control characters become spaces, then trim and cut.
	var controls: Dictionary = Sdk.device_details({"gpu": "\tNVIDIA\nGeForce\u0007RTX\u007f3060\r\n", "cpu": "AMD\u0085Ryzen"})
	_check(controls.system.get("gpu") == "NVIDIA GeForce RTX 3060", "device_details: control characters gave gpu %s" % [controls.system.get("gpu")])
	_check(controls.system.get("cpu") == "AMD Ryzen", "device_details: control characters gave cpu %s" % [controls.system.get("cpu")])
	_check(Sdk.device_details({"gpu": "\u0001\u0002"}).system.is_empty(), "device_details: a gpu of control characters was sent")
	# The numeric OS version.
	var os_cases := [
		["Windows", "10.0.19045", "10.0.19045"], ["Windows", "10.0.22631", "10.0.22631"], ["Windows", "10.0.22631.4317", "10.0.22631"],
		["Windows", "10.0", "10.0"], ["Windows", " 10.0.22631 ", "10.0.22631"], ["Windows", "1234567.0.1", ""], ["Windows", "", ""],
		["macOS", "10.15.7", "10.15.7"], ["macOS", "14.5", "14.5"], ["macOS", "14.5.0", "14.5.0"],
		["Linux", "6.5.0-41-generic", "6.5.0"], ["Linux", "6.8.12-valve2-1-neptune", "6.8.12"], ["Linux", "6", "6"],
		["Linux", "Linux", ""], ["Linux", "1.2.3.4.5", ""], ["Android", "14", "14"], ["Android", "15 (SDK 35 build 12592187)", "15"], ["Android", "35.12592187", ""], ["Android", "8.1.0", "8.1.0"],
		["iOS", "17.5.1", "17.5.1"], ["Web", "", ""], ["FreeBSD", "14.1-RELEASE", "14.1"],
	]
	for case in os_cases:
		_check(Sdk.os_version_of(case[0], case[1]) == case[2], "device_details: %s %s gave os_version %s, not %s" % [case[0], case[1], Sdk.os_version_of(case[0], case[1]), case[2]])
	# cpu_arch and graphics_api mappings.
	for case in [["x86_64", "x64"], ["x86_32", "x86"], ["arm64", "arm64"], ["arm32", "arm"], ["wasm32", "other"], ["rv64", "other"], ["", ""]]:
		_check(Sdk.cpu_arch_of(case[0]) == case[1], "device_details: cpu_arch %s gave %s" % [case[0], Sdk.cpu_arch_of(case[0])])
	var api_cases := [
		["d3d12", "Windows", "d3d12"], ["vulkan", "Linux", "vulkan"], ["vulkan", "Android", "vulkan"], ["metal", "iOS", "metal"],
		["opengl3", "Windows", "opengl"], ["opengl3", "Linux", "opengl"], ["opengl3", "Android", "opengles"], ["opengl3", "iOS", "opengles"],
		["opengl3_es", "Linux", "opengles"], ["opengl3_angle", "Windows", "opengles"], ["opengl3", "Web", "webgl2"],
		["dummy", "Windows", ""], ["dummy", "Web", ""], ["", "Windows", ""], ["software", "Windows", "other"],
	]
	for case in api_cases:
		_check(Sdk.graphics_api_of(case[0], case[1]) == case[2], "device_details: %s on %s gave graphics_api %s, not %s" % [case[0], case[1], Sdk.graphics_api_of(case[0], case[1]), case[2]])
	# A dummy renderer: no gpu, no gpu_driver, no graphics_api.
	_check(Sdk.device_details({"rendering_driver": "dummy", "gpu": "llvmpipe", "gpu_driver": "1.0"}).system.is_empty(), "device_details: a dummy renderer sent gpu values")
	# device_model only on Android and iOS.
	_check(Sdk.device_details({"os_name": "Windows", "device_model": "System Product Name"}).system.is_empty(), "device_details: device_model on desktop")
	_check(Sdk.device_details({"os_name": "iOS", "device_model": "iPhone15,2"}).system.get("device_model") == "iPhone15,2", "device_details: no device_model on iOS")
	# engine_version.
	for case in [[{"major": 4, "minor": 3, "patch": 0, "status": "stable"}, "4.3.0.stable"], [{"major": 4, "minor": 6, "patch": 0, "status": "beta 2"}, "4.6.0.beta 2"],
			[{"major": 4, "minor": 3, "patch": 0, "status": "st/able"}, ""], [{"major": 4, "minor": 3, "patch": 0, "status": "s".repeat(30)}, ""], [{"major": 4, "minor": 3}, ""], [null, ""]]:
		_check(Sdk.engine_version_of(case[0]) == case[1], "device_details: engine_version %s gave %s" % [case[0], Sdk.engine_version_of(case[0])])
	# Headless or web: empty strings, 0 and -1 are left out, and so are the empty objects.
	var empty: Dictionary = Sdk.device_details({
		"screen_width": 0, "screen_height": 0, "dpi": 0, "refresh_rate": -1.0, "os_name": "", "os_version": "   ",
		"cpu": "", "cpu_arch": "", "gpu": "", "gpu_driver": "", "rendering_driver": "", "cpu_cores": 0, "memory_bytes": -1,
	})
	_check(empty.screen.is_empty() and empty.system.is_empty() and empty.engine_version == "", "device_details: empty values were sent: %s" % [empty])
	var half: Dictionary = Sdk.device_details({"screen_width": 1920, "screen_height": 0, "cpu_cores": 1.5, "gpu": 3, "os_version": 10, "cpu": 7})
	_check(half.screen.is_empty() and half.system.is_empty(), "device_details: out of range values were sent: %s" % [half])
	# Every event has the same values; read once in init().
	_fresh()
	var sdk = load("res://fixture_sdk.gd").new()
	add_child(sdk)
	sdk.init(_fixture_options(OFFLINE_ENDPOINT, {"flush_at": 50}))
	sdk.track("device_event")
	sdk.device = {"gpu": "Changed", "screen_width": 800, "screen_height": 600, "engine_version": {"major": 9, "minor": 0, "patch": 0, "status": "dev"}}
	sdk.track("device_event_2")
	var expected_screen := {"width": 1920, "height": 1080, "dpi": 96, "refresh_rate": 144}
	var expected_system := {
		"os_version": "10.0.22631", "cpu": "AMD Ryzen 7 5800X 8-Core Processor", "cpu_arch": "x64", "cpu_cores": 16,
		"memory_mb": 32768, "gpu": "NVIDIA GeForce RTX 3060", "gpu_driver": "560.94", "vram_mb": 12288, "graphics_api": "d3d12",
	}
	_check(sdk._queue.size() >= 2, "device_details: no events")
	for entry in sdk._queue:
		var context: Dictionary = entry.event.context
		_check(context.get("screen") == expected_screen, "device_details: %s has screen %s" % [entry.event.get("event", entry.event.type), context.get("screen")])
		_check(context.get("system") == expected_system, "device_details: %s has system %s" % [entry.event.get("event", entry.event.type), context.get("system")])
		_check(context.app.get("engine_version") == "4.3.0.stable", "device_details: %s has engine_version %s" % [entry.event.get("event", entry.event.type), context.app.get("engine_version")])
	var first = _last_named(sdk, "device_event")
	if first != null:
		first.context.screen["width"] = 1
		first.context.system["cpu_cores"] = 1
	_check(sdk._context().screen.width == 1920 and sdk._context().system.cpu_cores == 16, "device_details: an event shares the screen or system object with the SDK")
	result["device_context"] = sdk._context()
	_stop(sdk)
	sdk.queue_free()
	# before_send can read screen, system and app but cannot change them.
	_fresh()
	var guarded = load("res://fixture_sdk.gd").new()
	add_child(guarded)
	guarded.init(_fixture_options(OFFLINE_ENDPOINT, {"flush_at": 50}))
	var seen := []
	guarded.set_before_send(func(event: Dictionary):
		seen.append(event.context.get("system", {}).get("gpu", ""))
		event.context["screen"] = {"width": 1, "height": 1}
		event.context.system["gpu"] = "Changed"
		event.context.erase("system")
		return event)
	guarded.track("guarded_event")
	var kept = _last_named(guarded, "guarded_event")
	_check(seen.has("NVIDIA GeForce RTX 3060"), "device_details: before_send did not see context.system")
	_check(kept != null and kept.context.get("screen") == expected_screen and kept.context.get("system") == expected_system, "device_details: before_send changed screen or system: %s" % [kept.context if kept != null else "no event"])
	guarded.set_before_send(func(event: Dictionary):
		event.context.app["engine_version"] = "0.0.0.changed"
		event["event"] = "renamed_event"
		return event)
	guarded.track("app_event")
	var app_kept = _last_named(guarded, "app_event")
	_check(app_kept != null and app_kept.context.app.get("engine_version") == "4.3.0.stable", "device_details: before_send changed engine_version")
	_stop(guarded)
	guarded.queue_free()
	# A device with nothing known: no screen and no system keys, no engine_version.
	_fresh()
	var bare = load("res://fixture_sdk.gd").new()
	bare.device = {"screen_width": 0, "screen_height": 0, "os_name": "", "os_version": "", "gpu": "", "cpu_cores": 0, "memory_bytes": -1}
	add_child(bare)
	bare.init(_fixture_options(OFFLINE_ENDPOINT, {"flush_at": 50}))
	bare.track("bare_event")
	var sent = _last_named(bare, "bare_event")
	var bare_context: Dictionary = sent.context if sent != null else {"screen": "no event"}
	_check(not bare_context.has("screen") and not bare_context.has("system") and not bare_context.get("app", {}).has("engine_version"), "device_details: empty objects were sent: %s" % [bare_context])
	_stop(bare)
	bare.queue_free()
	# The real engine read must not fail. Headless here: no screen and no
	# GPU values; the engine version is this Godot.
	var engine_sdk = Sdk.new()
	var real: Dictionary = Sdk.device_details(engine_sdk._read_device())
	engine_sdk.free()
	_check(typeof(real.get("screen")) == TYPE_DICTIONARY and typeof(real.get("system")) == TYPE_DICTIONARY, "device_details: the engine read failed")
	var info := Engine.get_version_info()
	_check(real.get("engine_version") == "%d.%d.%d.%s" % [info.major, info.minor, info.patch, info.status], "device_details: engine_version %s" % real.get("engine_version"))
	if DisplayServer.get_name() == "headless":
		_check(real.screen.is_empty() and not real.system.has("gpu") and not real.system.has("graphics_api"), "device_details: headless sent screen or GPU values: %s" % [real])
	_check(real.system.get("cpu_cores", 0) == OS.get_processor_count(), "device_details: cpu_cores is not the exact count")
	if OS.get_name() == "Linux":
		_check(String(real.system.get("os_version", "")).count(".") >= 1, "device_details: Linux os_version is not the kernel: %s" % real.system.get("os_version"))
	result["device_real"] = real
	_fresh()


## install_referrer (P-3032): on Android the SDK asks the Play Install
## Referrer plugin once per install and sends one install_referrer event. A
## fake plugin stands in for the Android singleton; each SDK here is one
## launch on the same state file. Needs no network.
func _install_referrer_mode(result: Dictionary) -> void:
	# 1. OK: one event with the three properties; the state says sent; the next
	# launch does not ask.
	_fresh()
	var ok = await _referrer_launch({}, [[0, "utm_source=google-play&utm_medium=organic", "1700000000", "1700000060"]])
	var sent = ok[1]
	_check(ok[0] == 1, "install_referrer: asked Play %d times, not once" % ok[0])
	_check(sent.size() == 1, "install_referrer: %d events after OK, not 1" % sent.size())
	if sent.size() == 1:
		_check(sent[0].properties == {"referrer": "utm_source=google-play&utm_medium=organic", "referrer_click_s": 1700000000, "install_begin_s": 1700000060}, "install_referrer: properties %s" % [sent[0].properties])
		_check(sent[0].type == "track" and sent[0].has("session_id"), "install_referrer: not a track event in the session: %s" % [sent[0]])
		result["install_referrer_event"] = sent[0].properties
	_check(_referrer_state() == "sent", "install_referrer: the state is %s after OK, not sent" % _referrer_state())
	var again = await _referrer_launch({}, [[0, "utm_source=other", "1", "2"]])
	_check(again[0] == 0 and again[1].is_empty(), "install_referrer: the next launch asked again (%d) or sent %d events" % [again[0], again[1].size()])

	# 2. OK with times of 0 (also as numbers): the times are left out; a long
	# referrer is cut to 1024 characters.
	_fresh()
	var zeros = await _referrer_launch({}, [[0, "x".repeat(2000), 0, "0"]])
	_check(zeros[1].size() == 1 and zeros[1][0].properties.keys() == ["referrer"] and String(zeros[1][0].properties.referrer).length() == 1024, "install_referrer: zero times or a long referrer: %s" % [zeros[1]])
	_fresh()
	var empty = await _referrer_launch({}, [[0, "", "0", "0"]])
	_check(empty[1].size() == 1 and empty[1][0].properties == {}, "install_referrer: an empty referrer: %s" % [empty[1]])

	# 3. SERVICE_UNAVAILABLE (1), SERVICE_DISCONNECTED (-1), another code (4), and
	# no answer: no event, nothing remembered, the next launch asks again.
	for answers in [[[1, "", "0", "0"]], [[-1, "", "0", "0"]], [[4, "", "0", "0"]], []]:
		_fresh()
		var retry = await _referrer_launch({}, answers)
		_check(retry[0] == 1 and retry[1].is_empty() and _referrer_state() == "", "install_referrer: %s sent %d events or remembered %s" % [answers, retry[1].size(), _referrer_state()])
		var next = await _referrer_launch({}, [[0, "utm_source=later", "0", "5"]])
		_check(next[0] == 1 and next[1].size() == 1 and _referrer_state() == "sent", "install_referrer: after %s the next launch did not ask and send" % [answers])

	# 4. FEATURE_NOT_SUPPORTED (2) and DEVELOPER_ERROR (3): remembered, never asked again.
	for code in [2, 3]:
		_fresh()
		var never = await _referrer_launch({}, [[code, "", "0", "0"]])
		_check(never[1].is_empty() and _referrer_state() == "unsupported", "install_referrer: code %d sent %d events or remembered %s" % [code, never[1].size(), _referrer_state()])
		var later = await _referrer_launch({}, [[0, "utm_source=x", "0", "0"]])
		_check(later[0] == 0 and later[1].is_empty(), "install_referrer: code %d was asked again" % code)

	# 5. Storefronts: play and none ask; another store does not.
	for storefront in ["play", "", "steam", "itch", "other"]:
		_fresh()
		var store = await _referrer_launch({"storefront": storefront}, [[0, "utm_source=s", "0", "0"]])
		var asks: bool = storefront == "play" or storefront == ""
		_check(store[0] == (1 if asks else 0) and store[1].size() == (1 if asks else 0), "install_referrer: storefront '%s' asked %d times" % [storefront, store[0]])

	# 6. Consent required and not given: no ask. After set_consent(true): one ask and the event.
	_fresh()
	var plugin = load("res://fake_referrer.gd").new()
	plugin.answers = [[0, "utm_source=consent", "0", "0"]]
	var sdk = _referrer_sdk(plugin, {"consent_required": true})
	await get_tree().process_frame
	_check(plugin.calls == 0, "install_referrer: asked before consent")
	sdk.set_consent(true)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(plugin.calls == 1 and _referrer_events(sdk).size() == 1, "install_referrer: after consent asked %d times, %d events" % [plugin.calls, _referrer_events(sdk).size()])
	_stop(sdk)
	sdk.queue_free()
	plugin.free()

	# 7. Consent withdrawn before Play answers: no event, nothing remembered.
	_fresh()
	plugin = load("res://fake_referrer.gd").new()
	plugin.answers = [[0, "utm_source=withdrawn", "0", "0"]]
	sdk = _referrer_sdk(plugin, {})
	sdk.set_consent(false)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(plugin.calls == 1 and _referrer_events(sdk).is_empty() and _referrer_state() == "", "install_referrer: an answer after set_consent(false) was used")
	_check(not plugin.is_connected("install_referrer", sdk._on_install_referrer), "install_referrer: still connected to the plugin after the answer")
	_stop(sdk)
	sdk.queue_free()
	plugin.free()

	# 8. Once per launch: a second set_consent(true) does not ask again.
	_fresh()
	plugin = load("res://fake_referrer.gd").new()
	sdk = _referrer_sdk(plugin, {})
	sdk.set_consent(true)
	sdk._try_install_referrer()
	await get_tree().process_frame
	_check(plugin.calls == 1, "install_referrer: asked %d times in one launch" % plugin.calls)
	_stop(sdk)
	sdk.queue_free()
	plugin.free()

	# 9. A build without the plugin (null), and the real SDK on this desktop: no
	# ask, no error, no event.
	_fresh()
	sdk = _referrer_sdk(null, {})
	await get_tree().process_frame
	_check(_referrer_events(sdk).is_empty() and _referrer_state() == "", "install_referrer: an event without the plugin")
	_stop(sdk)
	sdk.queue_free()
	var real = load("res://addons/manalens/manalens.gd").new()
	_check(real._install_referrer_source() == null, "install_referrer: a plugin on %s" % OS.get_name())
	real.free()

	# 10. The queue write fails (a directory where the queue file goes): the state
	# says sent only once the queue with the event is on disk.
	_fresh()
	DirAccess.make_dir_absolute("user://manalens_queue.json")
	plugin = load("res://fake_referrer.gd").new()
	plugin.answers = [[0, "utm_source=disk", "0", "0"]]
	sdk = _referrer_sdk(plugin, {})
	await get_tree().process_frame
	await get_tree().process_frame
	_check(_referrer_events(sdk).size() == 1 and _referrer_state() == "", "install_referrer: the state is %s before the queue is on disk" % _referrer_state())
	DirAccess.remove_absolute("user://manalens_queue.json")
	sdk._save_queue()
	_check(FileAccess.file_exists("user://manalens_queue.json") and _referrer_state() == "sent", "install_referrer: the state is %s after the queue write" % _referrer_state())
	_stop(sdk)
	sdk.queue_free()
	plugin.free()

	# 11. The queue is never written in that launch: the next launch asks again.
	_fresh()
	DirAccess.make_dir_absolute("user://manalens_queue.json")
	plugin = load("res://fake_referrer.gd").new()
	plugin.answers = [[0, "utm_source=lost", "0", "0"]]
	sdk = _referrer_sdk(plugin, {})
	await get_tree().process_frame
	await get_tree().process_frame
	_stop(sdk)
	sdk.queue_free()
	plugin.free()
	_check(_referrer_state() == "", "install_referrer: the state is %s with no queue on disk" % _referrer_state())
	DirAccess.remove_absolute("user://manalens_queue.json")
	var retried = await _referrer_launch({}, [[0, "utm_source=lost", "0", "0"]])
	_check(retried[0] == 1 and retried[1].size() == 1 and _referrer_state() == "sent", "install_referrer: after a failed queue write the next launch asked %d times" % retried[0])
	_fresh()


## One launch: the referrer SDK with a fake plugin that gives `answers`.
## The events of earlier launches count as sent (no queue file); the state
## file stays. Returns [the number of asks, the install_referrer events].
func _referrer_launch(values: Dictionary, answers: Array) -> Array:
	if FileAccess.file_exists("user://manalens_queue.json"):
		DirAccess.remove_absolute("user://manalens_queue.json")
	var plugin = load("res://fake_referrer.gd").new()
	plugin.answers = answers.duplicate(true)
	var sdk = _referrer_sdk(plugin, values)
	await get_tree().process_frame
	await get_tree().process_frame
	var out := [plugin.calls, _referrer_events(sdk)]
	_stop(sdk)
	sdk.queue_free()
	plugin.free()
	return out


func _referrer_sdk(plugin, values: Dictionary):
	var sdk = load("res://referrer_sdk.gd").new()
	sdk.plugin = plugin
	add_child(sdk)
	var options := {"flush_at": 50}
	options.merge(values, true)
	sdk.init(_fixture_options(OFFLINE_ENDPOINT, options))
	return sdk


func _referrer_events(sdk) -> Array:
	var events := []
	for entry in sdk._queue:
		if entry.event.get("event", "") == "install_referrer":
			events.append(entry.event)
	return events


func _referrer_state() -> String:
	var cfg := ConfigFile.new()
	if cfg.load("user://manalens.cfg") != OK:
		return ""
	return String(cfg.get_value("install_referrer", "state", ""))


## The tests run with the editor binary, so OS.has_feature("editor") is true.
## A test is a game run unless its mode sets _editor_run (P-2978). Here, below
## _fixtures(), so the fixture stacks keep their line numbers.
func _init() -> void:
	ManalensScript._editor_run = false


const ManalensScript := preload("res://addons/manalens/manalens.gd")


## game_updated (P-2978): at launch, after game_open, when the saved
## app_version or build is not the current one. previous_version and
## previous_build are the saved values (an empty one is left out). Never on
## the first open or in an editor run; editor runs do not change the saved
## values. Not on a quiet server build. Waits for consent. On disk at once.
## Needs no network.
func _game_updated_mode(result: Dictionary) -> void:
	_fresh()
	# 1. The first open: no game_updated; the values are saved.
	var first = _updated_launch({"app_version": "1.0.0", "build": "100"})
	_check(first == null, "game_updated: sent on the first open: %s" % [first])
	_check(_saved_app() == ["1.0.0", "100"], "game_updated: the first open did not save the values: %s" % [_saved_app()])
	# 2. The same values: no event.
	var same = _updated_launch({"app_version": "1.0.0", "build": "100"})
	_check(same == null, "game_updated: sent with the same values: %s" % [same])
	# 3. A new version and build: one game_updated right after game_open, on disk.
	var sdk = _updated_sdk({"app_version": "1.1.0", "build": "101"})
	var names := _queued_names(sdk)
	result["update_names"] = names
	_check(names.count("game_updated") == 1 and names.find("game_updated") == names.find("game_open") + 1, "game_updated: not once right after game_open: %s" % [names])
	var event = _last_named(sdk, "game_updated")
	result["game_updated"] = event
	var props: Dictionary = event.properties if event != null else {}
	_check(props == {"previous_version": "1.0.0", "previous_build": "100"}, "game_updated: wrong properties: %s" % [props])
	if event != null:
		_check(event.context.app.get("app_version", "") == "1.1.0" and event.context.app.get("build", "") == "101", "game_updated: the context has not the new values: %s" % [event.context.app])
	var disk = JSON.parse_string(FileAccess.get_file_as_string("user://manalens_queue.json"))
	_check(typeof(disk) == TYPE_ARRAY and JSON.stringify(disk).contains("\"game_updated\""), "game_updated: not on disk at once")
	_check(_saved_app() == ["1.1.0", "101"], "game_updated: the new values were not saved: %s" % [_saved_app()])
	_stop(sdk)
	sdk._queue.clear()
	sdk.queue_free()
	DirAccess.remove_absolute("user://manalens_queue.json")
	# 4. Only the build changes: both previous values are sent.
	var build_only = _updated_launch({"app_version": "1.1.0", "build": "102"})
	_check(build_only != null and build_only.properties == {"previous_version": "1.1.0", "previous_build": "101"}, "game_updated: a new build only: %s" % [build_only])
	# 5. An empty saved value is left out.
	var no_version = _updated_launch({"app_version": "", "build": "200"})
	_check(no_version != null and no_version.properties == {"previous_version": "1.1.0", "previous_build": "102"}, "game_updated: version removed: %s" % [no_version])
	var empty_previous = _updated_launch({"app_version": "2.0.0", "build": "200"})
	_check(empty_previous != null and empty_previous.properties == {"previous_build": "200"}, "game_updated: the empty previous_version was sent: %s" % [empty_previous])
	# 6. An editor run: no event, and the saved values do not change.
	ManalensScript._editor_run = true
	var editor = _updated_launch({"app_version": "3.0.0", "build": "300"})
	ManalensScript._editor_run = false
	_check(editor == null, "game_updated: sent in an editor run: %s" % [editor])
	_check(_saved_app() == ["2.0.0", "200"], "game_updated: an editor run changed the saved values: %s" % [_saved_app()])
	var after_editor = _updated_launch({"app_version": "3.0.0", "build": "300"})
	_check(after_editor != null and after_editor.properties == {"previous_version": "2.0.0", "previous_build": "200"}, "game_updated: wrong values after an editor run: %s" % [after_editor])
	# 7. Consent: nothing before set_consent(true), then game_updated.
	var waiting = _updated_sdk({"app_version": "3.1.0", "build": "310", "consent_required": true})
	_check(waiting._queue.is_empty(), "game_updated: events before consent")
	_check(_saved_app() == ["3.0.0", "300"], "game_updated: the values were saved before consent")
	waiting.set_consent(true)
	var consented = _last_named(waiting, "game_updated")
	_check(consented != null and consented.properties == {"previous_version": "3.0.0", "previous_build": "300"}, "game_updated: not sent after consent: %s" % [consented])
	_stop(waiting)
	waiting._queue.clear()
	waiting.queue_free()
	DirAccess.remove_absolute("user://manalens_queue.json")
	# 8. A quiet server build: no event, but the values are saved.
	var quiet = _updated_launch({"app_version": "4.0.0", "build": "400", "track_server_builds": false})
	_check(quiet == null, "game_updated: sent on a quiet server build: %s" % [quiet])
	_check(_saved_app() == ["4.0.0", "400"], "game_updated: a server build did not save the values: %s" % [_saved_app()])
	# 9. A new install (no anonymous ID) with old saved values: the first open, no event.
	var cfg := ConfigFile.new()
	cfg.load("user://manalens.cfg")
	cfg.erase_section("identity")
	cfg.save("user://manalens.cfg")
	var reinstall = _updated_launch({"app_version": "5.0.0", "build": "500"})
	_check(reinstall == null, "game_updated: sent on a first open with old values: %s" % [reinstall])
	_fresh()


## A launch with these options (flush_at 50, no sends): the SDK, still running.
func _updated_sdk(values: Dictionary):
	var sdk = load("res://fixture_sdk.gd").new()
	add_child(sdk)
	var options := {"flush_at": 50}
	options.merge(values, true)
	sdk.init(_fixture_options(OFFLINE_ENDPOINT, options))
	return sdk


## A launch, then a normal quit with the queue cleared (the next launch starts
## with an empty queue): the game_updated event of the launch, or null.
func _updated_launch(values: Dictionary):
	var sdk = _updated_sdk(values)
	var event = _last_named(sdk, "game_updated")
	_check(_queued_names(sdk).count("game_updated") <= 1, "game_updated: more than one in a launch")
	_stop(sdk)
	sdk._queue.clear()
	sdk.queue_free()
	if FileAccess.file_exists("user://manalens_queue.json"):
		DirAccess.remove_absolute("user://manalens_queue.json")
	return event


## The [app] values in the state file: [app_version, build].
func _saved_app() -> Array:
	var cfg := ConfigFile.new()
	if cfg.load("user://manalens.cfg") != OK:
		return []
	return [String(cfg.get_value("app", "app_version", "<none>")), String(cfg.get_value("app", "build", "<none>"))]


## editor_build (P-2978): in an editor run, context.app.build is editor_build
## (default "dev") in place of build; an empty editor_build means build. A game
## run always sends build. The Project Setting keeps an empty value. Needs no
## network.
func _editor_build_mode(result: Dictionary) -> void:
	const Settings := preload("res://addons/manalens/settings.gd")
	ManalensScript._editor_run = true
	_check(_builds({"build": "571"}) == ["dev"], "editor_build: the default is not dev on every event: %s" % [_builds({"build": "571"})])
	_check(_builds({"build": "571", "editor_build": "qa-editor"}) == ["qa-editor"], "editor_build: the option was not used")
	_check(_builds({"build": "571", "editor_build": ""}) == ["571"], "editor_build: empty did not mean build")
	_check(_builds({"editor_build": "dev"}) == ["dev"], "editor_build: not sent without a build")
	_check(_builds({"build": "571", "editor_build": "bad/label"}) == ["571"], "editor_build: a bad label was sent")
	ManalensScript._editor_run = false
	result["game_builds"] = _builds({"build": "571"})
	_check(_builds({"build": "571"}) == ["571"], "editor_build: a game run sent the editor build")
	_check(_builds({"build": "571", "editor_build": "qa-editor"}) == ["571"], "editor_build: a game run sent the editor build option")
	_check(_builds({}) == [""], "editor_build: a game run without a build sent one")
	# Project Settings: the default is dev; an empty value is kept (it means build).
	_check(Settings.options().get("editor_build", "") == "dev", "editor_build: the Project Setting default is not dev: %s" % [Settings.options()])
	ProjectSettings.set_setting(Settings.PREFIX + "editor_build", "")
	_check(Settings.options().has("editor_build") and Settings.options().editor_build == "", "editor_build: an empty Project Setting was left out")
	ProjectSettings.set_setting(Settings.PREFIX + "editor_build", null)
	_fresh()


## A fresh launch with these options: the distinct context.app.build values
## ("" for none) of its events.
func _builds(values: Dictionary) -> Array:
	_fresh()
	var sdk = _updated_sdk(values)
	sdk.track("build_event")
	var out := []
	for entry in sdk._queue:
		var value := String(entry.event.context.app.get("build", ""))
		if not out.has(value):
			out.append(value)
	_check(sdk._queue.size() >= 3, "editor_build: expected session_start, game_open and build_event")
	_stop(sdk)
	sdk.queue_free()
	return out


## steam_storefront (P-2978): with no storefront option, the storefront is
## steam when the SDK finds the Steam API (the same read as store_app_id). The
## option wins. Needs no network.
func _steam_storefront_mode(result: Dictionary) -> void:
	# 1. No Steam: no storefront.
	_check(_storefronts({}) == [""], "steam_storefront: a storefront without Steam")
	var steam = load("res://fake_steam.gd").new()
	steam.app_id = 480
	Engine.register_singleton("Steam", steam)
	# 2. Steam running: steam on every event, game_open first.
	result["with_steam"] = _storefronts({})
	_check(_storefronts({}) == ["steam"], "steam_storefront: not steam on every event: %s" % [_storefronts({})])
	# 3. The option wins.
	_check(_storefronts({"storefront": "itch"}) == ["itch"], "steam_storefront: Steam won over the option")
	# 4. A store_app_id option: Steam is still read for the storefront; the option App ID stays.
	_fresh()
	var manual = _app_id_sdk({"store_app_id": "1234560"})
	_check(_queue_storefronts(manual) == ["steam"] and _queue_app_ids(manual) == ["1234560"], "steam_storefront: with store_app_id: %s %s" % [_queue_storefronts(manual), _queue_app_ids(manual)])
	_stop(manual)
	manual.queue_free()
	# 5. Steam starts after the SDK: a later tick sets it.
	_fresh()
	steam.app_id = 0
	var slow = _app_id_sdk({})
	_check(_queue_storefronts(slow) == [""], "steam_storefront: a storefront with App ID 0")
	steam.app_id = 480
	slow._on_tick()
	_check(slow._context().app.get("storefront", "") == "steam", "steam_storefront: not set after Steam started")
	_stop(slow)
	slow.queue_free()
	# 6. Steam not running: no storefront.
	steam.running = false
	_check(_storefronts({}) == [""], "steam_storefront: a storefront while Steam is not running")
	Engine.unregister_singleton("Steam")
	steam.free()
	_fresh()


## The distinct storefront values ("" for none) of the events in the queue.
func _queue_storefronts(sdk) -> Array:
	var out := []
	for entry in sdk._queue:
		var value := String(entry.event.context.app.get("storefront", ""))
		if not out.has(value):
			out.append(value)
	return out


## A fresh launch with these options: the storefront values it sent.
func _storefronts(values: Dictionary) -> Array:
	_fresh()
	var sdk = _app_id_sdk(values)
	var out := _queue_storefronts(sdk)
	_check(sdk._queue.size() >= 3, "steam_storefront: expected session_start, game_open and app_id_event")
	_stop(sdk)
	sdk.queue_free()
	return out
