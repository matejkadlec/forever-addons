# Changelog: Forever Craft Queue

## 1.12.0

- New: with Forever Free Market 1.270.0, the queue can hold recipes you have not learned yet, for example the next steps of a leveling route. Such a row says "Alchemy: recipe not learned" in red, and its tooltip names the skill it needs and where to get the recipe
- Process queue passes over such a row and crafts the next one it can. When nothing else is left, it says "Stopped: learn Swiftness Potion first."
- Once you learn the recipe, the row is a normal one at its place. You do not have to add it again

## 1.11.0

- New: drag a row of the queue to another place with the left mouse button, so the last row gets to the top in one move. A line shows where it will land, and a long queue scrolls while you hold the row near its upper or lower edge. The arrows work as before

## 1.10.1

- Internal: the AddOn's folder has a guide for players now (`README.md`), nothing changes in the game

## 1.10.0

- Changed: "Open the queue panel with the profession window and when you add a recipe" is two settings now, one for the profession window and one for adding a recipe. If you use the AddOn already, both start with what you had set
- Changed: on a new install the queue panel opens with the profession window, and adding a recipe does not open it. Defaults on the settings page sets the same

## 1.9.4

- Internal: a comment in the settings code the AddOns share

## 1.9.3

- Internal: the AddOn's largest file is now five smaller ones, nothing changes in the game

## 1.9.1

- Internal: one of my other AddOns has a new name in the shared code and the license file, nothing changes in the game

## 1.9.0

- New: a row whose recipe needs a crafting station says so once its materials are there: "Leatherworking: requires Sewing Machine". Yellow: you can place the one in your bags. Orange: you can place one, but have none in your bags. Red: you cannot place one now, because your skill is too low or camp features are on cooldown. Next to the station the row looks as before
- New: a row's tooltip always names its station: near you, in your bags or your bank, the skill it asks for, and how long camp features are still on cooldown
- Changed: the queue panel is wider, so a row's second line is no longer cut

## 1.8.0

- New: the settings can differ per character. "Settings for" at the top of the page picks all characters or one of them, and Defaults asks before it changes anything. Every setting has a tooltip that says what it does
- New: the sound is two switches: "Sound when the queue is done" and "Sound when the queue stops or waits for you". The second one plays a short ping now, no longer the ready check. If you had the sound off, both are off
- New: "Chat line for each step of a run". Off, a run says only that the queue is done, or that it stopped and why
- New: "Flash the taskbar icon when the queue is done or waits for you", for long batches while you are in another window (off by default)
- New: "Open the queue panel" on the settings page shows the panel above the settings window
- Changed: what the game allowed without a key press, with "Try again", left the settings page. `/fcq debug` shows it, and `/fcq debug retry` tries again
- Changed: the record of your last runs, kept for finding bugs, is saved only after `/fcq debug trace`. The one saved so far is removed

## 1.7.9

- Fixed: when you close the profession window while the queue waits for "Continue", the mouse wheel is yours again at once. A wheel step no longer opens the window again
- Fixed: when you lower a row's count, remove the row or clear the queue while the game crafts that row, the queue now tells you that the game finishes its batch, how many crafts that is and how to stop it. Before, it said "done" while the game kept crafting
- Fixed: the "Craft queue done" line counts every craft of such a batch

## 1.7.8

- Fixed: a row that says "craft materials first" now has everything it needs once you click it. When a row above would take what you could craft, the row stays red, and its tooltip offers what you can make
- Fixed: a click on a row no longer costs it crafts it already had the materials for
- Fixed: after giving up a profession and learning it again, the queue no longer offers recipes you do not know any more. Open the profession's window once so it notices
- Fixed: a transmute or another recipe with a cooldown, queued several times, no longer stops the queue with "ended early" after its first craft. The queue goes on with the next row
- New: once the queue has seen a recipe on cooldown, it plans one craft of it at a time, so the rows below and the bag space line no longer count on all of them

## 1.7.7

- Internal: preparation for moving settings between characters, nothing changes in the game

## 1.7.3

- Internal: preparation for settings per character, nothing changes in the game

## 1.7.2

- Internal: the license file lists the libraries in my other AddOns too, nothing changes in the game

## 1.7.1

- The minimap button's tooltip names its clicks LMB and RMB

## 1.7.0

- Fixed: a row no longer says that materials are missing when a row above it makes them. Its tooltip shows where they come from: "8 in your bags + 2 from Cured Thick Hide (row 1)"
- Fixed: two rows that need the same material no longer both count all of it. The lower row shows what the rows above leave for it
- New: a row is orange when you can craft what it lacks from your bags. Its tooltip says what, and a click on the row queues it right above. Open each of your professions once so the queue knows your recipes
- New: Add to Queue and Add All to Queue also work when your bags hold nothing for a recipe yet but the queue makes its materials

## 1.6.1

- New: the queue panel tells you when your bags lack room for what the queue makes. It plays the queue through craft by craft and counts the slots that used up materials free, so it only speaks up when the room really runs out
- When you can make the room yourself, the line is orange and says how: stack items, or move reagents to the Reagent Bag. Hover it to see every item. Red means that is not enough, with the number of slots missing

## 1.5.1

- This changelog is new: from now on it lists what changed in every version, and it comes with the download

## 1.5.0

- Other AddOns can now add recipes to your queue. Forever Marketplace does it when you Ctrl+click one of its crafting picks

## 1.4.4

- Internal: the license file is part of the AddOn itself, with the same terms as before

## 1.4.3

- Internal: preparation for automatic updates on CurseForge, nothing changes in the game

## 1.4.2 (released 2026-12-15)

First release on CurseForge.

- One crafting queue across all your professions
- Add to Queue and Add All to Queue in the profession window put the selected recipe into the queue
- The queue panel shows what is left to craft and which materials are short; change a count, move a row up or down, or remove it
- Process queue crafts the queue row after row and opens the other profession when a row needs it. The game wants a key press or a click for each row: the Continue button, its key binding or one step of the mouse wheel
- Settings: `/fcq options`
