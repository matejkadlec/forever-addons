# Forever Spec Bars

An AddOn for **WoW: Forever** that keeps your action bars clean when you swap between your two talent specs.

A macro for a spell that only your other spec knows stays on the bar after a swap, shows a question mark and does nothing. This AddOn takes it off the bar, and puts it back into its slot when you swap back.

Your macros themselves are never changed or deleted. If it ever takes off a macro it should not, `/fsb undo` or `/fsb off` puts it back.

## What goes, and what never goes

- **Goes:** a macro on your action bars when your current spec knows none of its spells and your other spec knows one of them
- **Never goes:**
  - spells, items and everything else that is no macro (except a spell the game put there during the swap, see below)
  - macros without a spell (`/say`, `/script`, equipment)
  - macros with at least one spell you can cast now
  - macros of spells that neither of your specs has learned yet

It learns what a spec knows while you play that spec, and from the talents you bought in it.

## When

- A moment after you swap your spec and after you log in, once the game has finished changing your bars
- Never in combat: it waits for the end of the fight. Never while you hold something on the cursor
- The macro comes back when its spec is active again
- When the game itself put a spell into the macro's slot during the swap (it does that with spells it has just taught you), the spell makes room for the macro. A spell the swap put into another slot goes too when a macro that casts it came back. Every other new spell stays
- If you have put something else into its slot, that stays, and the macro waits: the chat says so once, `/fsb status` lists it, and it comes back at a later swap when the slot is free
- One chat line for each time it changed something: `[FSB] Took 1 macro off (Repent), put 2 back (Shock, Favor)`

## Commands

| Command | What it does |
| --- | --- |
| `/fsb` or `/fsb help` | Shows the commands |
| `/fsb on`, `/fsb off` | Switches the AddOn on or off, without a reload. Off puts back every macro it holds for this character, and for your others at their next login |
| `/fsb status` | Lists the macros it holds for each talent spec |
| `/fsb run` | Checks your action bars now |
| `/fsb undo` | Puts back what the last run took off |
| `/fsb options` | Opens the settings |
| `/fsb debug` | Starts a log of what the game does to your action bars, again to stop it, for a bug report. `/reload` saves it |

## Settings

`/fsb options`, or `Esc -> Options -> AddOns -> Jim's Forever AddOns -> Spec Bars`: switch it on or off, `Put macros back when the spec returns`, and `Chat messages` (Off, Changes or All).

## Good to know

- **Before you uninstall it,** type `/fsb off`, then log in once with each of your other characters that has two talent specs. It holds macros for each character apart, and a character gets its own back at its login
- **Use one AddOn for this at a time.** An AddOn that saves and restores whole bars for each spec (Spec Keeper, Barkeep, Myslot) would undo these changes, and this one theirs
- When several macros share a name, one of them leaves the bar only when all of them would. Give your macros names of their own
- On a character without a second talent spec it does nothing
- The AddOn shares a small piece of code with the other Jim's Forever AddOns: one minimap button "Jim's Forever AddOns" (an orange J; click: their overview page, right-click: a menu of their settings), one line at login, and `/jfa`, the list of them with their versions. `Show minimap button` on the overview page hides the button

## Bugs and ideas

Please report them on GitHub, not in the comments, so nothing gets lost:

- A bug: [bug report](https://github.com/matejkadlec/forever-addons/issues/new?template=bug_report.yml), with the AddOn's version (`/jfa` prints it), the game's version, what happened and what `/fsb status` prints
- An idea: [feature request](https://github.com/matejkadlec/forever-addons/issues/new?template=feature_request.yml)

## License

All Rights Reserved, Copyright (c) 2026 Matěj Kadlec, see `LICENSE`. You may download the AddOn and use it in your own game client; copying, changing, redistributing or republishing it needs the author's written permission. Source: https://github.com/matejkadlec/forever-addons
