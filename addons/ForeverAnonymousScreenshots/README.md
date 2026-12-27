# Forever Anonymous Screenshots

An AddOn for **WoW: Forever**. One command hides who is on your screen, so you can share a screenshot without showing anybody's name. The same command brings everything back as it was.

## What it hides

- The names above players and their pets, yours too, with guild names
- The names above companions (small pets), which show their owner's name too. The game has one setting for companions and critters, so the names of critters hide with them
- The nameplates of friendly players, and the names on the nameplates of enemy players (the game's nameplates and [Plater](https://www.curseforge.com/wow/addons/plater-nameplates)'s)
- The names of players and pets in the player, pet, target, target of target, focus and party frames
- The tooltips of players, their pets, companions and corpses
- The chat windows with their tabs and the line you type in. You can leave the chat on

The names of NPCs stay. Everything not in this list stays too, for example a name in another AddOn's window or in the guild list.

## How to use it

Type `/fas`, take the screenshot, type `/fas` again. Or set a key: `Options -> Keybindings -> Jim's Forever AddOns -> Toggle anonymous mode`.

- It stays on until you switch it off, also after a `/reload` or a relog, and it is on for all your characters. An orange line at login reminds you
- In a fight the names above players and the nameplates change only when the fight ends, and the chat says so. Everything else changes at once

## Your name settings come back

The AddOn changes the game's own name settings while the mode is on, and puts back exactly what you had when you switch it off, also after a `/reload`, a relog or a crash.

If names ever stay hidden with the mode off, type `/fas reset`. It puts back your own name settings, or the game's defaults when yours are not known. When it finds nothing to change but names that the game shows by default are off, the chat says how many, and `/fas reset` typed again turns them on.

## Settings

`/fas options`, or `Esc -> Options -> AddOns -> Jim's Forever AddOns -> Anonymous Screenshots`:

- `Anonymous mode` (off by default): the same as `/fas`
- `Also hide the chat windows` (on by default): switch it off and the chat stays while the names are hidden, for playing or recording. The names in the chat can be read then

Both are one for all your characters.

## Commands

| Command | What it does |
| --- | --- |
| `/fas` | Switches the anonymous mode on or off |
| `/fas on`, `/fas off` | Switches it on, or off |
| `/fas reset` | Switches it off and brings back names that stayed hidden |
| `/fas options` | Opens the settings |
| `/fas debug` | Prints the state of the mode, for a bug report |
| `/fas help` | Shows the commands |

## Good to know

- Before you share a screenshot, look at it once: the AddOn hides what is in the list above, nothing else
- With [Forever Enhanced Chat](https://github.com/matejkadlec/forever-addons#foreverenhancedchat) installed, nothing can be copied from the chat while this AddOn hides it. Neither AddOn needs the other
- The AddOn shares a small piece of code with the other Jim's Forever AddOns: one minimap button "Jim's Forever AddOns" (an orange J; click: their overview page, right-click: a menu of their settings), one line at login, and `/jfa`, the list of them with their versions. `Show minimap button` on the overview page hides the button

## Bugs and ideas

Please report them on GitHub, not in the comments, so nothing gets lost:

- A bug: [bug report](https://github.com/matejkadlec/forever-addons/issues/new?template=bug_report.yml), with the AddOn's version (`/jfa` prints it), the game's version, what happened and the output of `/fas debug`
- An idea: [feature request](https://github.com/matejkadlec/forever-addons/issues/new?template=feature_request.yml)

## License

All Rights Reserved, Copyright (c) 2026 Matěj Kadlec, see `LICENSE`. You may download the AddOn and use it in your own game client; copying, changing, redistributing or republishing it needs the author's written permission. Source: https://github.com/matejkadlec/forever-addons
