# Forever Range Indicator

An AddOn for Hunters in **WoW: Forever**. A small colored marker at your target's nameplate shows whether you can shoot it.

## The colors

| Color | Your target is |
| --- | --- |
| Blue | in Auto Shot range (8 to 35 yards, more with Hawk Eye) |
| Yellow | in range, but close to its edge: about 8 to 10 yards, or the last 5 yards (6 to 9 with Hawk Eye) |
| Red | too close, in the dead zone or in melee |
| Grey | too far away |

The marker sits above the top left corner of the nameplate. It works with the game's nameplates and with [Plater](https://www.curseforge.com/wow/addons/plater-nameplates).

## Settings

`/fri options`, or `Esc -> Options -> AddOns -> Jim's Forever AddOns -> Range Indicator`:

- **Shape:** circle, ring, square, diamond or triangle, with or without a dark outline
- **Size and position:** 6 to 32 pixels, at one of five places around the health bar, moved by up to 30 pixels each way
- **Colors:** one for each of the four states, each with its opacity. At 0% the marker is hidden in that state, for example to see it only near the edges of your range
- For all your characters or for one of them, with `Defaults`, `Import` and `Export`

## Commands

| Command | What it does |
| --- | --- |
| `/fri` or `/fri help` | Shows the commands |
| `/fri on`, `/fri off` | Shows or hides the marker, without a reload |
| `/fri options` | Opens the settings |
| `/fri debug` | Prints the range readings of your target, for a bug report |

## Good to know

- It does nothing on a character that is not a Hunter
- Enemy nameplates must be on. The marker shows as far as your target's nameplate does
- Whether you are in range comes from the game's own check of Auto Shot. The distance to the edges is an estimate in steps, so the yellow zones are approximate; they need a few seconds after login
- When the game hides the range from AddOns, the marker only tells in range (blue) from out of range (grey)
- The AddOn shares a small piece of code with the other Jim's Forever AddOns: one minimap button "Jim's Forever AddOns" (an orange J; click: their overview page, right-click: a menu of their settings), one line at login, and `/jfa`, the list of them with their versions. `Show minimap button` on the overview page hides the button

## Bugs and ideas

Please report them on GitHub, not in the comments, so nothing gets lost:

- A bug: [bug report](https://github.com/matejkadlec/forever-addons/issues/new?template=bug_report.yml), with the AddOn's version (`/jfa` prints it), the game's version, what happened and the output of `/fri debug`
- An idea: [feature request](https://github.com/matejkadlec/forever-addons/issues/new?template=feature_request.yml)

## License

All Rights Reserved, Copyright (c) 2026 Matěj Kadlec, see `LICENSE`. You may download the AddOn and use it in your own game client; copying, changing, redistributing or republishing it needs the author's written permission. The libraries in `Libs/` keep their own licenses: LibRangeCheck-3.0 (MIT) and LibStub (public domain). Source: https://github.com/matejkadlec/forever-addons
