# From 42 seconds to 7: loading a 3D game in the browser

*Post type on itch.io: Tech Discussion. Good timing: three to four weeks after launch.*

The Rune Bastion demo is a full 3D Godot 4.7 game in a browser tab. The first web build took 41.6 seconds to reach the title screen on a 20 Mbit/s connection. Now it takes about 7. The game did not get smaller or uglier along the way. This is what helped.

| 20 Mbit/s, desktop Chrome | Title screen | First battle ready |
|---|---|---|
| One big file | 41.6 s | 41.6 s |
| Split in two | 9.6 s | 34.6 s |
| Split in five | 7.3 s | 24.9 s |
| + smaller engine | 6.7–7.0 s | 25.3–25.8 s |

(The last two rows are the same within what the test varies from run to run, except for the engine download itself.)

## 1. Send the title first

A Godot web export is one engine file and one data file, and nothing shows until both are in. We split the data into five parts in the order a player meets them: title, menus, first battle, tower upgrades, later regions. The title needs only 2.4 MB of data. The rest arrives while you look at the menu.

The hard part is not the splitting. It is making sure no screen asks for a file that has not arrived. A script plays through the menus and the first battle with parts missing on purpose, and the build fails if anything reaches for them. The same check now guards the demo, which does not contain the full game's heroes and bosses at all.

## 2. Leave out what the game does not use

Godot can be compiled without modules. We left out physics, navigation, XR, networking and a few others. The engine download went from 5.5 to 4.4 seconds in the same test.

## 3. Compile the shaders before the fight

The browser version has no shader cache on disk, so the first fireball of a battle used to stop the game while the browser compiled its shader. Now everything that can appear in a battle is drawn once behind the loading screen. We count compiles during a test battle, and the number has to be zero.

## 4. itch.io compresses for you

We ship our files gzipped on our own site. On itch.io the CDN does that itself, and a file that is already compressed gets unpacked twice and breaks. So the itch.io package holds plain files. If your Godot game loads everywhere except on itch.io, look there first.

![Moonwood in the full game](../media/moonwood.gif)

Questions about any of this are welcome in the comments.
