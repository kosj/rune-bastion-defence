class_name LandData
## The lie of the land of every region: lakes, coasts, gorges, cliffs, waterfalls, paved ground.
## Read by Land (scripts/core/land.gd), which cuts it into the terrain and builds the water.
##
## Shapes (metres, x to the east, z toward the camera), joined together:
##   ["c", x, z, rx, rz]        ellipse
##   ["l", [[x, z], ...], r]    line with round ends (a stream, a ridge), r = half width
##   ["r", x, half]             the winding north-south river of the river maps
##   ["h", nx, nz, d]           everything on the far side of a line (a coast): nx*x + nz*z > d
##   ["road", r]                everything further than r from any road (the walls of a gorge)
## A shape with "-" in front ("-c", "-l", "-h") is cut out of the ones before it.
##
## water: kind (Land.KINDS), y = surface, d = depth, n = how ragged the shore is
## high:  h = height of the plateau, n = how ragged the cliff is
## falls: at = middle of the lip, w = width, top / bot = heights, kind; faces the camera
## paved: ground covered with cobblestones
## road:  "cobble" (the roads are dirt otherwise)
## shore: colour of the bank, where the usual one of that water does not suit the region
## props: [what, x, z, turn, scale, keep-clear radius], see Scenery._prop
##
## Keep shapes 2.6 m off the roads (cliffs melt away there by themselves; water is bridged) and off
## the build plots: tools/check_land.sh.
const DATA := {
	"greenvale": {
		# a hill spring: a small fall into a lily pond in the loop of the road
		"high": [{"h": 4.6, "n": 0.9, "s": [["c", -7, -22, 13, 6.2]]}],
		"water": [
			{"kind": "pond", "y": -0.4, "d": 1.1, "n": 0.5, "s": [["c", -8, -11.2, 4.6, 3.3]]},
			{"kind": "river", "y": 4.35, "d": 0.7, "n": 0.2, "s": [["l", [[-8, -34], [-8, -15.5]], 1.2]]},
		],
		"falls": [{"at": [-8, -16.2], "w": 2.3, "top": 4.35, "bot": -0.4, "kind": "water"}],
	},
	"twinfords": {
		"high": [{"h": 3.6, "n": 0.8, "s": [["c", -27, -2, 5.5, 5]]}, {"h": 4.2, "n": 0.9, "s": [["c", -15, -25, 15, 5.5]]}],
		"water": [
			{"kind": "river", "y": -0.42, "d": 1.1, "n": 0.25, "s": [["r", -15.0, 3.2], ["c", -14, 0, 5.4, 4.4], ["-c", -13.4, 0.2, 1.7, 1.5]]},
			{"kind": "river", "y": 3.9, "d": 0.7, "n": 0.2, "s": [["l", [[-15, -34], [-15.4, -20.5]], 2.4]]},
			{"kind": "pond", "y": -0.4, "d": 1.1, "n": 0.5, "s": [["c", 21.5, 11.5, 5.2, 3.6]]},
		],
		"falls": [{"at": [-15.6, -20.6], "w": 4.6, "top": 3.9, "bot": -0.42, "kind": "water"}],
	},
	"frostwind": {
		"high": [{"h": 5.0, "n": 1.0, "s": [["l", [[6.5, -19], [5.5, -10], [6.2, -3.5]], 2.0], ["c", 6, -22, 9, 5]]},
			{"h": 5.6, "n": 1.1, "s": [["c", -24, -20, 12, 4.8]]}],
		"water": [
			{"kind": "ice", "y": -0.3, "d": 0.8, "n": 0.5, "s": [["c", -12.6, 4.6, 5.6, 6.6]]},
			{"kind": "ice", "y": -0.3, "d": 0.8, "n": 0.4, "s": [["c", 23.5, 8.8, 5.0, 4.2]]},
		],
		"falls": [{"at": [5.6, -2.0], "w": 1.7, "top": 4.6, "bot": 0.0, "kind": "ice"}],
	},
	"moonwood": {
		"high": [{"h": 4.4, "n": 1.0, "s": [["c", 6, -20, 12, 6]]}],
		"water": [
			# the crescent mere
			{"kind": "moon", "y": -0.4, "d": 1.2, "n": 0.25, "s": [["c", -22.5, 4.5, 6.4, 6.4], ["-c", -19.4, 3.0, 4.6, 4.6]]},
			{"kind": "moon", "y": -0.4, "d": 1.0, "n": 0.4, "s": [["c", 3.5, -11.4, 4.4, 2.6]]},
			{"kind": "moon", "y": 4.1, "d": 0.7, "n": 0.2, "s": [["l", [[3.5, -34], [3.5, -15.0]], 0.9]]},
		],
		"falls": [{"at": [3.5, -15.2], "w": 1.8, "top": 4.1, "bot": -0.4, "kind": "moon"}],
	},
	"trollgorge": {
		"high": [{"h": 4.8, "n": 1.0, "s": [["road", 7.7]]}],
		"water": [{"kind": "gorge", "y": -6.4, "d": 1.4, "n": 0.5, "s": [["l", [[-3, -40], [-2.6, -18], [-3.6, -6], [-2.6, 6], [-3.6, 18], [-3, 40]], 1.9]]}],
	},
	"citadel": {
		"high": [{"h": 4.6, "n": 0.9, "s": [["c", 12, -18.5, 11, 4.6]]}],
		"water": [
			{"kind": "lava", "y": -0.45, "d": 0.9, "n": 0.5, "s": [["c", -17.5, -3.2, 6.6, 3.6], ["l", [[-17, -3], [-27, -3.6], [-48, -2.6]], 1.5]]},
			{"kind": "lava", "y": -0.45, "d": 0.9, "n": 0.5, "s": [["c", 16.5, 11.4, 5.4, 3.0]]},
		],
		"props": [["fortress", 12.6, -16.6, 0, 1.0, 5.0], ["lamp", 6.4, -14.0, 0, 1.1], ["lamp", 19.0, -14.0, 0, 1.1]],
	},
	"falls": {
		"high": [{"h": 7.0, "n": 1.1, "s": [["c", -9, -23, 21, 10.4]]}, {"h": 5.0, "n": 1.0, "s": [["c", 24, -19, 13, 6.4]]}],
		"water": [
			{"kind": "river", "y": -0.42, "d": 1.3, "n": 0.4, "s": [["c", -3.6, -7.0, 5.0, 4.0], ["l", [[-3.6, -5], [-2.2, 2], [-4.4, 8], [-4, 14], [-6, 36]], 1.7]]},
			{"kind": "river", "y": 6.6, "d": 0.8, "n": 0.2, "s": [["l", [[-5, -40], [-3.6, -13.0]], 2.6]]},
		],
		"falls": [{"at": [-3.7, -12.4], "w": 5.0, "top": 6.6, "bot": -0.42, "kind": "water"}],
		"shore": Color(0.46, 0.5, 0.45),
		"props": [["column", -14.5, 14.2, 0, 0.9], ["stump", -16.8, 13.4, 40, 0.9], ["fallen", -20.5, 11.5, 200, 0.9, 2.4], ["column", 13.6, 8.6, 0, 0.9], ["stump", 11.4, 10.4, 0, 0.9], ["stump", 15.8, 11.4, 80, 0.9]],
	},
	"temple": {
		"high": [{"h": 3.2, "n": 0.7, "s": [["c", 20, -17, 9, 5.4]]}],
		"water": [
			{"kind": "swamp", "y": -0.36, "d": 0.9, "n": 0.7, "s": [["c", -16.2, -1.0, 4.4, 6.4]]},
			{"kind": "swamp", "y": -0.36, "d": 0.9, "n": 0.7, "s": [["c", 18.6, -4.4, 4.6, 3.8]]},
			{"kind": "swamp", "y": -0.36, "d": 0.9, "n": 0.7, "s": [["c", 3.0, 11.4, 4.2, 3.4], ["l", [[3, 12], [6, 34]], 2.0]]},
		],
		"paved": [["c", 0.6, -6.0, 3.6, 3.4]],
		"props": [["column", -3.0, -9.4, 0, 1, 0.9], ["column", 4.3, -9.4, 20, 1, 0.9], ["column", -2.4, -2.6, 0, 1, 0.9], ["stump", 3.6, -2.9, 10, 1, 0.9], ["crystals", 0.6, -6.0, 0, 1.9, 1.8],
			["column", 13.4, -13.6, 0, 1.05, 0.9], ["column", 17.2, -11.2, 0, 1.05, 0.9], ["stump", 21.2, -10.6, 0, 1.05, 0.9], ["column", 25.4, -11.6, 0, 1.05, 0.9],
			["fallen", -14.6, -12.6, 160, 1, 2.6], ["stump", -18.4, -13.8, 0, 1], ["column", -28.6, 9.4, 0, 1], ["stump", -26.2, 12.6, 0, 1], ["fallen", 12.6, 15.0, 10, 1, 2.0]],
	},
	"harbor": {
		"high": [{"h": 4.2, "n": 0.9, "s": [["c", -26, -1.5, 5, 3.6]]}],
		"water": [{"kind": "sea", "y": -0.42, "d": 1.8, "n": 0.7, "s": [["h", 0.05, 1.0, 12.9], ["-c", -28, 15, 15, 6.5], ["r", 14.0, 3.1]]}],
		"paved": [["c", 1.5, 11.6, 5.5, 1.8]],
		"props": [["pier", 3.5, 16.4, 90, 1.0, 3.0], ["pier", 3.5, 23.4, 90, 1.0, 3.0], ["ship", 9.4, 18.6, 172, 1.0, 0.0], ["ship", -5.6, 21.0, 24, 1.0, 0.0], ["ship", 24.0, 17.2, -62, 0.9, 0.0],
			["barrels", 1.4, 11.8, 20, 1.0], ["barrels", -0.6, 12.4, 80, 0.85], ["house", -4.6, 11.4, 160, 0.9, 2.6], ["lamp", 5.6, 11.8, 0, 1.1], ["barrels", 6.8, 13.0, 10, 0.8, 0.8]],
	},
	"capital": {
		"high": [{"h": 3.4, "n": 0.8, "s": [["c", -20, -21, 14, 5.6]]}],
		"water": [{"kind": "river", "y": -0.42, "d": 1.2, "n": 0.06, "s": [["l", [[29.6, -40], [29.2, -12], [30.2, 1.0], [29.4, 14], [29.6, 40]], 1.7]]}],
		"paved": [["c", -18.5, 6.5, 6.8, 5.6], ["c", 21, -10.5, 6.5, 4.6]],
		"road": "cobble",
		"props": [["fountain", -18.5, 6.5, 0, 0.95, 2.6], ["house", -24.4, 3.0, 60, 0.95, 2.6], ["house", -19.0, 0.9, 5, 0.9, 2.6], ["house", -12.6, 3.6, -55, 0.95, 2.6], ["house", -25.6, 9.6, 105, 0.9, 2.6], ["house", -20.4, 13.0, 170, 0.95, 2.6],
			["lamp", -15.4, 9.4, 0, 1.0, 0.8], ["lamp", -21.6, 9.4, 0, 1.0, 0.8], ["barrels", -14.6, 6.6, 0, 0.9, 1.0],
			["house", 17.0, -13.4, 25, 0.95, 2.6], ["house", 22.6, -14.2, -5, 0.95, 2.6], ["house", 26.0, -8.6, -80, 0.9, 2.6], ["lamp", 19.6, -9.6, 0, 1.0, 0.8], ["barrels", 23.4, -10.6, 40, 0.9, 1.0]],
	},
	"hollow": {
		"high": [{"h": 4.6, "n": 1.0, "s": [["c", 3, -20, 11, 6.4]]}],
		"water": [
			{"kind": "abyss", "y": -4.6, "d": 1.0, "n": 0.6, "s": [["c", -12.4, -1.6, 5.2, 4.8]]},
			{"kind": "abyss", "y": -4.6, "d": 1.0, "n": 0.6, "s": [["c", 23.5, 8.2, 5.0, 4.4]]},
		],
	},
}
