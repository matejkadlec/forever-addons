# Forever Tracking Aid

An AddOn for Hunters in **WoW: Forever**. Pick a target, and your tracking switches to its creature type: Track Beasts for a beast, Track Humanoids for a humanoid.

## What it does

- Switches to Track Beasts, Demons, Dragonkin, Elementals, Giants, Humanoids or Undead when you pick a neutral or hostile target of that type
- Uses only tracking you have learned
- After a change of tracking the game needs 1.5 seconds before the next one. A target you pick sooner gets its tracking when that time is over, if it is still your target
- You can still change your tracking by hand at any time

## Settings

`/fta options`, or `Esc -> Options -> AddOns -> Jim's Forever AddOns -> Tracking Aid`:

- `Keep Find Herbs, Find Minerals and other tracking` (off by default): while such a tracking is on, no target changes it. With it off, the first fitting target takes Find Herbs away
- `Switch for`: a box for each creature type, all on by default. A type that is off leaves your tracking alone
- `Chat line for each tracking switch` (on by default)
- For all your characters or for one of them, with `Defaults`

## Commands

| Command | What it does |
| --- | --- |
| `/fta` or `/fta help` | Shows the commands |
| `/fta on`, `/fta off` | Switches the AddOn on or off, without a reload |
| `/fta options` | Opens the settings |

## Good to know

- It does nothing on a character that is not a Hunter
- **In a fight** the game can hide the creature type of a target from AddOns. Your tracking then stays as it is, and the chat says so once per session. Out of combat it normally works on every target of these types
- The AddOn shares a small piece of code with the other Jim's Forever AddOns: one minimap button "Jim's Forever AddOns" (an orange J; click: their overview page, right-click: a menu of their settings), one line at login, and `/jfa`, the list of them with their versions. `Show minimap button` on the overview page hides the button

## Bugs and ideas

Please report them on GitHub, not in the comments, so nothing gets lost:

- A bug: [bug report](https://github.com/matejkadlec/forever-addons/issues/new?template=bug_report.yml), with the AddOn's version (`/jfa` prints it), the game's version, what happened
- An idea: [feature request](https://github.com/matejkadlec/forever-addons/issues/new?template=feature_request.yml)

## License

All Rights Reserved, Copyright (c) 2026 Matěj Kadlec, see `LICENSE`. You may download the AddOn and use it in your own game client; copying, changing, redistributing or republishing it needs the author's written permission. Source: https://github.com/matejkadlec/forever-addons
