# Changelog: Forever Craft Queue

## 1.7.6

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
