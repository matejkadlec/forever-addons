# Forever Craft Queue

An AddOn for **WoW: Forever** that adds a crafting queue across all your professions to the profession window. Queue what you want to make, then craft it row after row, one press per row.

## First steps

1. Open a profession. The queue panel opens to the right of its window
2. Pick a recipe and click one of the two buttons above Create All:
   - **Add All to Queue:** as many as your bags hold the materials for, the number Create All shows
   - **Add to Queue:** the number in the box next to Create All
3. Add recipes of your other professions the same way. A recipe that is already in the queue is set to the new number, not added on top
4. Press **Process queue**. When a row is done, press **Continue** for the next one: the button, your key for it, or one step of the mouse wheel

Two keys can be set under `Esc -> Options -> Keybindings -> Jim's Forever AddOns`: one for Process queue, one that shows or hides the queue panel.

## The queue panel

Type a new count into a row and press Enter, or remove it with the X. To move a row, drag it to its new place with the left mouse button (a line shows where it will land; dropped outside the list it stays where it was), or use its arrows. The color of a row's second line says what it needs, and its tooltip lists every material:

| Color | What it means |
| --- | --- |
| Grey | Ready to craft |
| Red | Materials are missing for all or some of the crafts, or the recipe is on cooldown. Or you have not learned the recipe yet ("Alchemy: recipe not learned"): the tooltip says what it needs, and the row is a normal one as soon as you learn it. Or you cannot place the crafting station it needs now: your skill is too low, or camp features are on cooldown |
| Orange | You can craft the missing materials from your bags: click the row to queue them above it. Or the row needs a crafting station, and you have none in your bags |
| Yellow | The row needs a crafting station, and you have one in your bags |

A row counts what your bags hold, without what the rows above it use, plus what they make. A line under the list tells you when your bags lack room for what the queue makes, and what to stack or to move to the Reagent Bag.

## While it crafts

- The button reads **Stop**: the current batch is finished, then the queue stops. Process queue goes on from there later
- A row in another profession may take two presses: one opens the profession, the next one crafts
- A row without materials, on cooldown or with a recipe you have not learned yet is passed over
- The queue stops by itself and says why when nothing can be crafted, when you move or get into a fight, or when you close the profession window. The rest stays queued

## Commands

| Command | What it does |
| --- | --- |
| `/fcq` | Shows or hides the queue panel |
| `/fcq on`, `/fcq off` | Switches the AddOn on or off, without a reload. The queue stays saved |
| `/fcq clear` | Empties the queue, after a question |
| `/fcq options` | Opens the settings |
| `/fcq debug` | Prints the state of the queue and of the profession window, for a bug report |
| `/fcq help` | Shows the commands |

## Settings

`/fcq options`, or `Esc -> Options -> AddOns -> Jim's Forever AddOns -> Craft Queue`, for all your characters or for one of them: when the queue panel opens and whether it docks to the profession window, the question before the queue is emptied, the mouse wheel, the sounds, the chat lines, and a flashing taskbar icon when the queue is done or waits for you (off by default). Every setting has a tooltip.

## Good to know

- The press for each row is a rule of the game: it starts a craft only on a key press or click
- When you lower or remove the row that is being crafted, the game still finishes the batch it was given. The AddOn tells you how many crafts that is
- The AddOn knows the recipes of a profession, to offer them for missing materials, once you have opened its window
- The bank is not counted for bag space
- Each character has a queue of its own, and it is still there after you log out
- With [Forever Free Market](https://www.curseforge.com/wow/addons/forever-free-market), Ctrl+click on a craft on its Picks tab or on a recipe on its Learn tab adds it to the queue, on Learn also one you have not learned yet. Neither AddOn needs the other
- The AddOn shares a small piece of code with the other Jim's Forever AddOns: one minimap button "Jim's Forever AddOns" (an orange J; click: their overview page, right-click: a menu of their settings), one line at login, and `/jfa`, the list of them with their versions. `Show minimap button` on the overview page hides the button

## Bugs and ideas

Please report them on GitHub, not in the comments, so nothing gets lost:

- A bug: [bug report](https://github.com/matejkadlec/forever-addons/issues/new?template=bug_report.yml), with the AddOn's version (`/jfa` prints it), the game's version, what happened and the output of `/fcq debug`
- An idea: [feature request](https://github.com/matejkadlec/forever-addons/issues/new?template=feature_request.yml)

## License

All Rights Reserved, Copyright (c) 2026 Matěj Kadlec, see `LICENSE`. You may download the AddOn and use it in your own game client; copying, changing, redistributing or republishing it needs the author's written permission. Source: https://github.com/matejkadlec/forever-addons
