# Changelog: Forever Camp Features

## 1.9.5

- `/fcf debug` says that the AddOn's channel is behind your channels only once your finds go out on it: for a few seconds after a `/reload` or after switching sharing on again it now says that it still waits

## 1.9.4

- Internal: a comment in the settings code the AddOns share

## 1.9.3

- Sharing with everyone now also works when there is a free number between your chat channels (for example 1, 3 and 4): before, the AddOn left its own channel a few seconds after joining it, so only your guild and group heard of your finds and you heard only of theirs. Your channels keep their numbers
- When the AddOn's channel cannot take a message, your guild and group hear of the camp feature at once, and the channel is tried again
- `/fcf debug` says why the AddOn's channel is not joined in more cases

## 1.9.2

- Internal: one of my other AddOns has a new name in the shared code and the license file, nothing changes in the game

## 1.9.1

- Made-up reports of other players can do less: at most 12 of the camp features you know at a time come from one player, and reports count only from the AddOn's own channel, your guild and your party or raid, never from a whisper
- Another player's report no longer shortens the time of a camp feature you found in range yourself, which could make it alert you a second time

## 1.9.0

- Settings per character: the settings page has "Settings for" at the top, where a character can get settings of its own, the camp feature switches included. Without them everything stays as it was, for all characters
- The settings page is new: titled groups, a tooltip on every setting that also says why a greyed one does not count now, Defaults that asks first and can be undone, and Import and Export to copy settings to another character or as text
- New: "Stays for" sets how long an alert's text shows (2 to 30 seconds, 6 as before)
- New: "Chat line" prints the camp feature and its coordinates only without a waypoint (as before), always or never
- New: "Hold alerts until the fight is over" keeps the text and the sound of a camp feature found in a fight until the fight ends, if it still stands then. Off by default
- New: "Shared camp features only within" keeps those that other players report from farther away quiet until you come close enough. The whole zone by default, as before
- New: "Share with": everyone who runs the AddOn (as before), or your guild and group only, which keeps you out of the AddOn's chat channel and its member list
- "Reset on reload" is gone from the settings, and one that was on counts as off: `/fcf debug reset` lets every known camp feature alert once more when you want it
- `/fcf test` shows what a real alert would: no text while the text is switched off (the chat says so), no sound while the sound is off
- Clearer names: "Text on the screen", "Set a TomTom waypoint", "Point TomTom's arrow at it"; chat lines say "Forever Camp Features"
- The alert timings are saved only while `/fcf debug timing` is on

## 1.8.15

- A camp feature that was switched off during a `/reload` (alone, with its profession, or with "Show camp features others found" off) now gets its waypoint back too when you switch it on again while it still stands: before, it stayed without one

## 1.8.14

- `/fcf off` now removes the AddOn's TomTom waypoints at once, and TomTom's arrow no longer stays on one of them: before, they stayed until a `/reload`. `/fcf on` brings back those of the camp features that still stand
- Switching a camp feature off (alone, with its profession or with All off), or "Show camp features others found", now removes its waypoints at once and moves the arrow to the next find: before, both stayed for up to 15 minutes. Switched on again, the waypoints come back
- Waypoints you set yourself are never touched

## 1.8.13

- A camp feature just over a city's gate or a zone's border that you already stand at no longer keeps TomTom's arrow: it moves on to the next one, as it does on your own side
- A camp feature you find at a gate or a border while the AddOn cannot send yet (the first seconds after a login, or while the game holds back AddOn messages) and then walk past to the other side now reaches the players on both sides: before, only those on the second side heard of it

## 1.8.12

- Pointing at a player or a pet that is named like a camp feature ("Iron Oven", a pet "Loom") no longer alerts you
- A camp feature at a city's gate or a zone's border that you see from one side and walk up to on the other alerts once and has one waypoint, at its exact place

## 1.8.10

- Another player's camp feature you stand at no longer alerts you as a new one in the moment its 15 minutes end, no longer stays in the list and on the map for 15 more minutes, and is no longer sent to the other players as seen just now
- A camp feature whose 15 minutes are over no longer alerts the players who hear of it at that moment
- A camp feature you find in the first seconds after a login now reaches the other players as soon as the AddOn's channel is joined, not up to 5 minutes later or not at all
- A camp feature you place in the first seconds after a login, or while the game holds back AddOn messages, now reaches the other players as soon as it can go out: before, they never heard of it
- A message the game refuses is sent again a moment later

## 1.8.8

- Internal: preparation for moving settings between characters, nothing changes in the game

## 1.8.4

- Internal: preparation for settings per character, nothing changes in the game

## 1.8.3

- Internal: the license file lists the libraries in my other AddOns too, nothing changes in the game

## 1.8.2

- The minimap button's tooltip names its clicks LMB and RMB

## 1.8.1

- Your own camp feature stays quiet also when another one of the same kind stands close to it, and the other one still alerts you

## 1.8.0

- A camp feature you place yourself no longer alerts you: no text, no sound, no waypoint and no chat line. The new option "Alert for camp features I place" brings these alerts back
- Your own camp feature no longer alerts you as a new one in the moment before it disappears

## 1.7.4

- Internal: the README links the AddOn's CurseForge page, nothing changes in the game

## 1.7.3

- This changelog is new: from now on it lists what changed in every version, and it comes with the download

## 1.7.2

- Internal: preparation for automatic updates on CurseForge, nothing changes in the game

## 1.7.1 (released 2026-12-15)

First release on CurseForge.

- Alerts you to camp features nearby: campfires, Cookie's Feast, the Iron Oven, the Tanning Rack, the Alchemy Laboratory and every other camp feature of WoW: Forever, with their coordinates, a text on the screen and a sound
- Finds them when you come into range with a recipe that needs them, when you point your cursor at them, and through other players who run the AddOn
- With TomTom: a waypoint on every find, and the arrow points to the most useful one
- In a big camp the most useful finds come first, with at most 3 alerts on the screen
- You pick which camp features alert you, the sound, and the font, colors and place of the text: `/fcf options`
