# Forever Gamepad Rebind

An AddOn for **WoW: Forever** that puts your keyboard layout on your gamepad. Each button, alone or with LT or RT held, becomes the **second keybinding** of what a keyboard key does. The key keeps working, and the pad does the same.

**This is a Beta.** It writes into your keybindings, but nothing when you install it or log in: that starts with `Save` in its table. `/fgr off` takes out only what it wrote.

## First steps

1. Type `/fgr`. A table opens, with one row for each keyboard key: the key, what it does now, the gamepad button and whether it is bound. You can keep playing while it is open
2. To change a button, click its cell and press the button on the pad. Hold LT or RT first for a combination such as LT + X. Or right-click the cell and pick from a list
3. `Add a row` takes any other key or mouse button. The minus at the end of a row removes it
4. Click `Save`. `Options -> Keybindings` now shows each button as the second keybinding

The table comes filled with a layout: 1 to 4 on X, A, B, Y, Alt-1 to Alt-4 on the D-pad, Shift-1 to Shift-4 on RT + X, A, B, Y, Ctrl-1 to Ctrl-4 on RT + the D-pad, and 13 more keys. It works once you click `Save`. `Reset to default layout` brings it back into the table.

## What it does with your keybindings

- **It never overwrites one.** When a button already does something else, or an action has two keybindings already, the row turns red and says why
- **It removes only what it wrote:** when you clear or remove a row, or with `/fgr off`
- A button you bound yourself in Options shows orange and is left alone
- In combat keybindings cannot change. You can edit and save, and they change when the fight ends
- It changes no other setting of the game

## With the game's Gamepad UI

The Gamepad UI (`Options -> Gameplay -> Gamepad`) normally keeps the pad's buttons for itself. While none of its menus is open, the buttons of your table come first. When you open your bags or a vendor, the pad works that window as usual. `Take priority over the Gamepad UI` in the settings switches this off.

## Settings

`/fgr options`, or `Esc -> Options -> AddOns -> Jim's Forever AddOns -> Gamepad Rebind`:

- `Button names`: Xbox, PlayStation or plain numbers. Only the names change
- A table for all your characters, or one of its own for a character. Your characters share the account keybindings, so a character's own table is written there only when you click `Apply`
- `Import` and `Export`, the table included, and `Defaults`

## Commands

| Command | What it does |
| --- | --- |
| `/fgr` | Shows or hides the table |
| `/fgr on`, `/fgr off` | Switches the AddOn on or off, without a reload. On writes the saved table into your keybindings, off removes the keybindings it wrote |
| `/fgr options` | Opens the settings |
| `/fgr debug` | Prints each gamepad button you press and what it does, again to stop |
| `/fgr help` | Shows the commands |

## Good to know

- **Before you uninstall it,** type `/fgr off`, or the keybindings it wrote stay in your options. When the chat then shows `[Apply]`, click it: they go only with that click. Your characters share the account keybindings, and a character with Character Specific Keybindings has a set of its own. So do this on one character that uses the account keybindings, and on each one with Character Specific Keybindings. On the later ones the chat may show `[Apply]` right after login, before you type anything: click it there too
- The row of the right mouse button (LT + X) talks to, loots or attacks what is under your cursor in the world. It cannot right-click an item in your bags
- Version 1.60.2 of the game changes how its Gamepad UI uses LT and RT. The buttons with LT or RT held have not been checked there yet. If they do nothing for you, please send a report
- The AddOn shares a small piece of code with the other Jim's Forever AddOns: one minimap button "Jim's Forever AddOns" (an orange J; click: their overview page, right-click: a menu of their settings), one line at login, and `/jfa`, the list of them with their versions. `Show minimap button` on the overview page hides the button

## Bugs and ideas

Please report them on GitHub, not in the comments, so nothing gets lost:

- A bug: [bug report](https://github.com/matejkadlec/forever-addons/issues/new?template=bug_report.yml), with the AddOn's version (`/jfa` prints it), the game's version, what happened and what `/fgr debug` prints when you press the button
- An idea: [feature request](https://github.com/matejkadlec/forever-addons/issues/new?template=feature_request.yml)

## License

All Rights Reserved, Copyright (c) 2026 Matěj Kadlec, see `LICENSE`. You may download the AddOn and use it in your own game client; copying, changing, redistributing or republishing it needs the author's written permission. Source: https://github.com/matejkadlec/forever-addons
