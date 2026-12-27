# Eleven regions, ten events: making the map fight back

*Post type on itch.io: Game Design. Good timing: one to two weeks after launch.*

An early version of Rune Bastion had eleven regions that all played the same. Code looked for free ground beside the road and put building plots there. It worked, and it was dull: every region had the same plots with different grass.

This is what we changed.

## 1. The land came first

Each region now starts from one place you can name: a crescent lake in Moonwood, a deep gorge in Troll King's Gorge, lava below the Black Citadel, the open sea at Storm Harbor. Lakes, cliffs and waterfalls are written as simple shapes, and the game carves the ground from them. Heroes and soldiers walk around water and cliffs, so the shape of the land matters in play, too.

![The Black Citadel erupts](../media/lava.gif)

## 2. Every plot is a decision

Plots are now fixed, spread along the whole road. Most regions have two or three that lie on a rune:

- **Hawk**: 20% more range
- **Power**: 20% more damage
- **Haste**: 20% faster attacks

A rune on the best spot would need no thought. So runes sit on spots that are not the obvious first pick, where the bonus has to make up for a shorter stretch of road.

## 3. Something happens every third wave

| Region | Event | What you can do about it |
|---|---|---|
| Twin Fords | The river floods the bridges and slows whoever crosses | Put firepower by the bridges |
| Frostwind Pass | A blizzard cuts tower range by 15% and slows enemies by 22% | Build close to the road |
| Moonwood | Full moon: hidden enemies show, magic hits 30% harder, wolves and bats are faster | Lean on mage towers |
| Troll King's Gorge | Rocks fall on marked spots, on friend and foe | Pull your soldiers back |
| Storm Harbor | Raider ships silence the two towers nearest the sea | Spread out inland |
| Shadow Hollow | Darkness cuts range by 25%, except near the hero | Move the hero to your guns |

We held every event to three rules. You can see it coming. There is something for you to do. And it is never only bad news.

## How we checked it

Playing eleven regions by hand after every change takes too long, so two simulated players do it: one plays well, one plays like a first-timer who often builds at random and reacts late. If the first-timer suddenly loses far more often in one region, we look at that region again.

Which event caught you out? Tell us below.
