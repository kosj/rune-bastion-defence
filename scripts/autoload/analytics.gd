extends Node
## Anonymous play statistics (Google Analytics 4, web builds only).
##
## The page (web/shell.html, window.rbStats) loads Google's tag only when this turns it on, and
## never on a local test server, so automated runs (browser_test.py, itch_frame_test.py) send
## nothing. Players can switch it off in Settings (Game.share_stats). The player is a random id in
## the browser's storage; nothing personal is sent. Every event goes through event() below.
##
## Events (parameters to register as custom dimensions/metrics in GA4 to see them in reports):
##   game_ready    load_ms, lang, device (mobile/desktop), quality
##   level_start   level (1-based), mode (campaign/iron/elite/daily/endless), difficulty, hero
##   level_end     the same + result (win/lose/quit), wave, waves, lives, stars, time_s, fps
##   hero_select   hero
## The page adds platform (itch/github/crazygames/web) and app_version (the build id) to all of them.

const DIFFS := ["normal", "heroic", "easy"]

var _web := false
var _js: JavaScriptObject
# frames and real time since the battle started, for the average frame rate in level_end
var _frames := 0
var _since := 0
var _ready_sent := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_web = OS.has_feature("web")
	apply()

func _process(_delta: float) -> void:
	_frames += 1

## Turns the page's tag on or off to match the setting.
func apply() -> void:
	if not _web:
		return
	JavaScriptBridge.eval("window.rbStats && window.rbStats.enable(%s)" % ("true" if Game.share_stats else "false"), true)

func event(name: String, params := {}) -> void:
	if not _web or not Game.share_stats or Game.testing:
		return
	if _js == null:
		_js = JavaScriptBridge.get_interface("rbStats")
		if _js == null:
			return
	_js.event(name, JSON.stringify(params))

## The title is up for the first time this visit.
func game_ready() -> void:
	if _ready_sent:
		return
	_ready_sent = true
	event("game_ready", {"load_ms": Time.get_ticks_msec(), "lang": TranslationServer.get_locale().substr(0, 2), "device": "mobile" if Game.is_mobile else "desktop",
		"quality": "high" if Game.high_quality else "low"})

func mode() -> String:
	return "endless" if Game.endless else "elite" if Game.elite else "iron" if Game.challenge else "daily" if Game.daily else "campaign"

func level_params(level_idx: int, hero_id: String) -> Dictionary:
	return {"level": level_idx + 1, "mode": mode(), "difficulty": DIFFS[clampi(Game.difficulty, 0, 2)], "hero": hero_id}

func level_start(level_idx: int, hero_id: String) -> void:
	_frames = 0
	_since = Time.get_ticks_msec()
	event("level_start", level_params(level_idx, hero_id))

## extra: result, wave, waves, lives, stars, time_s
func level_end(level_idx: int, hero_id: String, extra: Dictionary) -> void:
	var p := level_params(level_idx, hero_id)
	p.merge(extra)
	var secs := (Time.get_ticks_msec() - _since) / 1000.0
	if _since > 0 and secs > 1.0:
		p["fps"] = int(round(_frames / secs))
	event("level_end", p)
