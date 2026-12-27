# Forever Map Tweaks

An AddOn for **WoW: Forever** with small changes to the game's own maps: the size of the zone's name above the minimap, and the size of your arrow on the world map and the minimap.

## What it does

- **Zone name above the minimap:** a text size of your own (8 to 24), no name at all, or as the game shows it
- **Your arrow on the world map:** smaller or bigger, 0.3 to 2 times its normal size
- **Your arrow on the minimap:** bigger, 1 to 3 times its normal size. The game does not let AddOns resize this arrow, so a bigger one is drawn over it; it cannot get smaller

## Settings

`/fmt options`, or `Esc -> Options -> AddOns -> Jim's Forever AddOns -> Map Tweaks`:

- `Enable Forever Map Tweaks`: off, everything looks as Blizzard made it
- `Minimap zone text`: `Custom font size` with its size (the default, 14), `Hide zone text` or `Blizzard default`
- `Custom world map arrow size` (on by default) with its size, 0.90x by default
- `Bigger minimap arrow` (off by default) with its size
- Both arrows keep their size in the settings while they are switched off
- For all your characters or for one of them, with `Defaults`, `Import` and `Export`

## Commands

| Command | What it does |
| --- | --- |
| `/fmt` or `/fmt help` | Shows the commands |
| `/fmt on`, `/fmt off` | Switches the AddOn on or off, without a reload |
| `/fmt zone <8-24\|hide\|default>` | Size of the zone's name, no name, or the game's |
| `/fmt arrow map <0.3-2\|default>` | Size of your arrow on the world map |
| `/fmt arrow minimap <1-3\|default>` | Size of your arrow on the minimap |
| `/fmt options` | Opens the settings |
| `/fmt debug` | Prints the sizes of both arrows, for a bug report |

## Good to know

- **With Mapster or Leatrix Maps:** both have a size for the arrow on the world map too. While `Custom world map arrow size` is on, the size set here counts; switch it off and theirs is back at once
- Values are rounded to the steps of the settings page: text sizes to whole numbers, the world map arrow to 0.05, the minimap arrow to 0.1
- The AddOn shares a small piece of code with the other Jim's Forever AddOns: one minimap button "Jim's Forever AddOns" (an orange J; click: their overview page, right-click: a menu of their settings), one line at login, and `/jfa`, the list of them with their versions. `Show minimap button` on the overview page hides the button

## Bugs and ideas

Please report them on GitHub, not in the comments, so nothing gets lost:

- A bug: [bug report](https://github.com/matejkadlec/forever-addons/issues/new?template=bug_report.yml), with the AddOn's version (`/jfa` prints it), the game's version, what happened and the output of `/fmt debug`
- An idea: [feature request](https://github.com/matejkadlec/forever-addons/issues/new?template=feature_request.yml)

## License

All Rights Reserved, Copyright (c) 2026 Matěj Kadlec, see `LICENSE`. You may download the AddOn and use it in your own game client; copying, changing, redistributing or republishing it needs the author's written permission. Source: https://github.com/matejkadlec/forever-addons
