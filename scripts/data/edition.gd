class_name Edition
## Which edition this build is: the full game, or the free demo that runs in the browser on
## itch.io. The demo is a build with the "demo" feature (export presets "WebDemo" and
## "WebDemoMobile", written by tools/edition_presets.py from the list below). Natively,
## `-- demo=1` turns any build into the demo: that is how the checks and screenshots run it.
##
## The demo has the first DEMO_LEVELS regions with DEMO_HEROES, every tower and its masteries, the
## iron and elite challenges of its regions, upgrades and talents. Endless mode, the daily
## challenge, the later regions and the other heroes are the full game's.
##
## "full_only" lists the assets the demo does not ship (globs on the source path, like the chunk
## lists in pack_chunks.gd): what is sold is not in the free download. Nothing in the demo may ask
## for them; Content.allows() refuses them and logs a CHUNK MISS (tools/check_demo.sh).

const DEMO_LEVELS := 3
const DEMO_HEROES := ["kael", "sera"]

const DATA := {
	# EDITION-JSON-BEGIN
	"full_only": [
		"assets/characters/ranger*", "assets/characters/aldric*", "assets/characters/lich*",
		"assets/characters/shade*", "assets/characters/skeleton*", "assets/characters/bat*",
		"assets/characters/wyvern*",
		"assets/models/w_hammer*", "assets/models/w_pshield*", "assets/models/w_shield*",
		"assets/ui/backdrop/menu_ranger*", "assets/ui/backdrop/menu_aldric*",
		"assets/audio/voice/ren_*", "assets/audio/voice/aldric_*",
		"assets/audio/music/battle_dark*"
	]
	# EDITION-JSON-END
}

static var demo: bool = OS.has_feature("demo") or "demo=1" in OS.get_cmdline_user_args()

## A region only the full game has.
static func locked(level: int) -> bool:
	return demo and level >= DEMO_LEVELS

static func hero_allowed(id: String) -> bool:
	return not demo or id in DEMO_HEROES

## An asset the demo does not ship.
static func missing(path: String) -> bool:
	if not demo:
		return false
	var p := path.trim_prefix("res://")
	for g in DATA["full_only"]:
		if p.match(g):
			return true
	return false

## Achievements that need something only the full game has (by statistic).
const FULL_STATS := ["boss_kills", "stars", "ogre_king_kills", "ren_wins", "aldric_wins", "endless_wave",
	"lich_kills", "shade_kills", "daily_wins", "daily_streak_best"]
const FULL_ACHIEVEMENTS := ["iron_all", "elite_all"]

static func achievement_allowed(a: Dictionary) -> bool:
	return not demo or not (a["stat"] in FULL_STATS or a["id"] in FULL_ACHIEVEMENTS)

## Address of the full game's store page: written into the page by tools/package_web.py
## (RB_STORE_URL). Without it, the itch.io page the demo is embedded in; "" when neither is known.
static func store_url() -> String:
	if not OS.has_feature("web"):
		return ""
	var u = JavaScriptBridge.eval("""(() => {
		if (window.RB_STORE) return window.RB_STORE;
		try { const r = new URL(document.referrer); if (/\\.itch\\.io$/.test(r.hostname)) return r.href; } catch (e) {}
		return '';
	})()""", true)
	return u if u is String and (u as String).begins_with("https://") else ""
