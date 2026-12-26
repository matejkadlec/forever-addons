# Forever Camp Features

On CurseForge: [Forever Camp Features](https://www.curseforge.com/wow/addons/forever-camp-features). The CurseForge app installs it and keeps it up to date for you.

An AddOn for **WoW: Forever** that tells you when a camp object is near: a campfire, Cookie's Feast, the Iron Oven, the Tanning Rack, a forge, a loom and every other camp feature of Forever's camping. It shows where the object is, puts a [TomTom](https://www.curseforge.com/wow/addons/tomtom) arrow on it, and shares what it finds with the other players who run it.

You can use another player's camp object when you know the recipe that needs it (an Iron Oven for the most advanced cooking recipes, a Master Forge, an Arcane Forge, ...). Placed objects only stay about 15 minutes, so knowing where one stands right now is what counts.

## How it finds objects

The game gives AddOns no list of the objects around you, so the AddOn learns about them in several ways. Each reports a camp feature as soon as the game lets the AddOn know about it (the AddOn looks 4 times a second), and each has its limits.

| Way | Range | What it needs | Limits |
| --- | --- | --- | --- |
| **In range** | Where you stand | A recipe you know that needs the object nearby ("Requires: Iron Oven"; a flask's "Requires: Alchemy Lab" counts as the Alchemy Laboratory) | Only objects a recipe of yours needs; open each profession window once so the AddOn learns your recipes (the Iron Oven, the forges, the Alchemy Laboratory and the Molten Foundry are asked by their recipes before that). Anvils are skipped: a city anvil answers the same |
| **Soft target** | The game's interact range | The game's interact key switched on (in its Controls options), or a gamepad | Only camp features you can interact with, and only the one the game offers you; nothing to point at. The AddOn changes no game setting. Counts as in range |
| **Hover** | As far as you can see | Point your cursor at the object | The game tells the AddOn the object's name, not where it is, so the place shown, and the TomTom waypoint ("Tanning Rack (seen from here)"), is where you stood; finding the object in range later moves the waypoint to the exact place. A name the game is still loading is read the moment it arrives, and an object that comes under a cursor you do not move (you walk or turn the camera) is found too. Anvils are skipped here too, and so is a player or a pet that is named like a camp feature |
| **Nameplates** | As far as nameplates show | A camp feature that is a unit (the Engineering bots may be), with its kind of nameplates shown | Counts as in sight, like a hover |
| **Shared** | The whole zone and beyond | Other players who run the AddOn | Only what others placed or found in range, as they report it (see Reports of other players below) |

When you place a camp object yourself, or find one in range, the AddOn sends it to the other players who run the AddOn (see Privacy below); an object you stay in range of goes out again every 5 minutes, for players who arrive later. What cannot go out at once (in the first seconds after a login, before the AddOn's channel is joined, or while the game holds back AddOn messages) goes out as soon as it can; a placed object never once its 15 minutes are over.

### Reports of other players

The AddOn cannot check whether a camp object another player reports really stands there, so it limits what reports that are not true can do:

- Reports are taken only from the AddOn's own channel, your guild and your party or raid, never from a whisper
- One player's reports count at most 6 times a minute, and at most 12 of the camp objects you know at a time can come from one player; further ones are dropped until one of the 12 is gone or you see it yourself
- A report never shortens the time of an object you found in range yourself
- A reported object nobody reports again is gone after 15 minutes at the latest

"Show camp features others found" off ignores all reports, and "Share with: My guild and group only" takes only those of your guild and your party or raid.

## The alert

For an object in your current zone:

- A text on a grey rounded background, a quarter of the screen above its center (above your character), for example `Iron Oven at 38.5, 73.6, Ironforge`, with the distance and the age for a shared one; the font, its size, both colors and the place can be changed in the settings
- A sound, Raid Warning unless you pick another one of the game's sounds in the settings
- With TomTom: a waypoint on it, with its pins on the minimap and the world map. Without TomTom: the coordinates in the chat ("Chat line" in the settings prints them always or never instead). An object found by hovering gets its waypoint where you stood: the game only tells the AddOn that much. TomTom removes a waypoint by itself when you arrive at it (its "Clear waypoint distance"), and drops these waypoints at a `/reload`: the AddOn then sets them again for the objects it still knows, without an alert and without moving the arrow
- The same object alerts once for as long as it is known, also when you leave its zone and come back or see it from both sides of a zone's border or a city's gate ("Alert me only once per feature", on by default). It alerts again when it moved. With the option off it also alerts again every time you come back to its zone. A `/reload` keeps what has alerted; `/fcf debug reset` lets every known object alert once more. An object that expired is dropped and its waypoint removed
- What you switch off loses its waypoints at once: all of them with `/fcf off`, those of a feature you switch off, those of other players' finds with "Show camp features others found" off. The arrow moves to the next find, and waypoints you set yourself are never touched. Switched on again, the camp features that still stand get theirs back, except one that you or TomTom had removed

A camp object you placed yourself causes no alert of any kind on the character that placed it; `/fcf` still lists it, and other players still hear of it while sharing is on. With "Alert for camp features I place" on, it alerts like any other object as soon as it is found in range or by hovering.

In a fight an alert comes at once. With "Hold alerts until the fight is over" on, its text and its sound wait for the end of the fight and come then, if the object still stands; the waypoint and the chat line do not wait.

With a distance under "Shared camp features only within", an object another player reports from farther away causes no alert until you come that close; `/fcf` lists it all the same. What you find yourself always alerts, and where the game does not tell your position (in an instance) there is no limit.

### Many camp features at once

Every camp feature has a fixed priority, from 1 (the highest) to 3:

- **1:** the Iron Oven, the Master Forge, the Arcane Forge (recipes need them nearby) and every other profession's skill 300 feature (Alchemy Laboratory, Anarchist's Workbench, Plague Doctor's Laboratory, Fishing Hut, Seed Hybridizer, Sewing Machine, Molten Foundry, Trapper's Workbench, Loom)
- **2:** the skill 140 features (Fermenter, Anvil, Arcane Salvager, Repair Bot, Toxin Study, Fishing Rack, Greenhouse, Tanning Rack, Rock Garden, Field Guide, Spinning Wheel), the Expert Campfire and Cookie's Feast
- **3:** the skill 20 features (Mana Well, Sharpening Wheel, Enchanted Lute, Reagent Bot, First Aid Kit, Fish Bowl, Incense Candle, Camp Tent, Lodestone, Camp Chair, Faction Banner), the Basic and the Journeyman Campfire

In a big camp:

- At most 3 alert lines show, the highest priority on top, then the newest. With more, a smaller line under them says `... and 2 more Camp Features`; when a line above ends, the next one moves up, and the line disappears when none are left
- A burst of finds (each less than 1.5 seconds after the one before) plays the sound once
- Without TomTom the chat gets the same: the 3 highest of a burst and one `... and X more Camp Features` line, printed together when the burst is over
- Every find keeps its TomTom waypoint. Unless you switch "Point TomTom's arrow at it" off, TomTom's arrow points to the highest-priority find of your zone, then the nearest one, then the newest: a lower-priority find never takes the arrow from a higher one. When you reach the arrow's camp feature (come within TomTom's arrival distance of it), remove its waypoint or it expires, the arrow moves to the next one by the same rule. A find right where you stand (in range, by the soft target, by hovering or by a nameplate: its waypoint is where you stand) counts as reached at once, so it never takes the arrow

## Privacy

With "Share the camp features I place or find" on (the default), the AddOn sends a short AddOn message whenever you place a camp object or find one in range (and every 5 minutes while you stay in range of it): **which object, the map, its coordinates and when it was placed or seen**. Nothing else is in the message. Other players' AddOns see your character as the sender, as with every AddOn message.

The messages go through a hidden chat channel the AddOn joins by itself (`ForeverCampFeatures`). It never takes a number in front of your own channels: it joins a few seconds after you enter the world, once your channels (General, LocalDefense, Trade and the ones you joined yourself) are in, and takes the first number after the last of them. When a number between your channels is free, the AddOn joins an empty placeholder channel on it for a few seconds (`ForeverCampFeaturesHold1`, and so on), so that its own channel lands behind yours, and then leaves the placeholder; when a channel of yours is joined behind it later, it leaves and joins again the same way. Your channels keep their numbers all the time. Neither the channel nor a placeholder appears in a chat window, and none of their messages or notices print. Nothing is sent on the channel before it has its number after yours. When it cannot be joined, cannot get such a number or does not take a message, the messages go to your guild and your party or raid instead; `/fcf debug` says why.

Versions before 1.6.0 joined the channel so that the game joined it again at your next login as number 1, which moved General to 2 and every other channel one number up. The first login with 1.6.0 or later moves it behind your channels and leaves it once per character, with one chat line; if your channel numbers still look shifted after it, log out and back in. Turn sharing off in the settings to send nothing; turn "Show camp features others found" off to ignore what others send.

Like any chat channel, `ForeverCampFeatures` has a member list: anyone who joins it (`/join ForeverCampFeatures`) can see your character there, so they can tell that you run the AddOn and are online. The AddOn stays in the channel while either "Share the camp features I place or find" or "Show camp features others found" is on; with both off, or with `/fcf off`, it leaves the channel at once (in a fight, once the fight is over).

"Share with: My guild and group only" keeps you out of the channel and its member list too: the messages then go to your guild and your party or raid, and only theirs are read. Players who share with everyone send through the channel, so you hear only of the finds of those who picked this as well or could not join the channel.

The channel is a temporary one: the game leaves it when you log out, so disabling or deleting the AddOn leaves it at your next login.

## Commands

| Command | What it does |
| --- | --- |
| `/fcf` (or `/campfeatures`) | Lists the known camp objects of your zone with their coordinates, distance and age |
| `/fcf on`, `/fcf off` | Enables or disables the AddOn without a reload; off also removes its TomTom waypoints, on brings back those of the camp features that still stand |
| `/fcf test` | Shows a test alert, as a real one would come with your settings |
| `/fcf options` | Opens the settings |
| `/fcf debug` | Prints what each way of finding objects sees right now, and what TomTom did with the last waypoint (for bug reports) |
| `/fcf debug objects` | Prints every camp object with its item and placement spell |
| `/fcf debug timing` | Switches timing on or off: each alert then prints how fast it came and when each way noticed the object (the last 20 are saved while it is on) |
| `/fcf debug reset` | Lets every known camp object alert once more |
| `/fcf help` | Shows the commands |
| `/jfa` | Lists the Jim's Forever AddOns you have loaded, with their versions |

## Settings

`Esc -> Options -> AddOns -> Jim's Forever AddOns -> Camp Features`:

- "Settings for" at the top: All characters, or a set of its own for a character, which then holds every setting of the page; the place of the alerts and the known camp objects stay the same for all. Defaults asks first and can be undone; Import and Export copy the settings to another character or as text
- Every setting has a tooltip: what it does, its default and, while it is greyed, why it does not count now ("Needs TomTom.")
- General: Enable Forever Camp Features, and Test, which shows an alert as a real one would come now
- Text: "Text on the screen", how long it stays (2 to 30 seconds, default 6), Font (the game's fonts, plus LibSharedMedia's when another AddOn loaded it), Size (10-40, default 20), Text color, Background (color and opacity; opacity 0 shows no background; default grey at 50%). Move shows the alerts as a preview you drag anywhere; Done (or a right-click on the preview) keeps the place, Reset position puts it back a quarter of the screen above the center
- Sound: on or off, and a list of every sound of the game, A-Z, that scrolls; picking one plays it, resting the mouse on one plays it after a moment, and the ▶ button next to it plays the chosen one. Default: Raid Warning
- Waypoint and chat
  - "Set a TomTom waypoint" (on by default)
  - "Point TomTom's arrow at it" (on by default): TomTom's arrow points to the highest-priority camp feature of your zone (see Many camp features at once); off leaves the arrow alone. A red note next to it tells you when TomTom's own arrow is disabled, because TomTom then shows none
  - "Chat line": only without a waypoint (the default), always or never
- When it alerts
  - "Alert me only once per feature" (on by default): a camp feature that alerted stays quiet for as long as it is known, also when you come back to its zone
  - "Alert for camp features I place" (off by default): a camp feature you placed on this character also alerts you once it is found in range or by hovering
  - "Hold alerts until the fight is over" (off by default)
- Sharing: "Share the camp features I place or find" and "Show camp features others found" (both on by default), "Share with" (everyone who runs the AddOn, or your guild and group only) and "Shared camp features only within" (the whole zone by default, up to 2000 yards), with a note on what is sent and who can see that you run the AddOn
- Features: every camp feature of every profession, each on or off (all on by default), one group per profession with a line between the groups
  - All on and All off switch every feature; a click on a profession's name switches that profession's features on, or off when all of them are on
  - Search: type a part of a name and every feature that does not match is greyed out, so the ones you look for stand out; a profession's name matches its whole group. The search only helps you find a feature: it changes no setting, and it is empty again when you leave the page

## Good to know

- Only English texts so far; every text is in `Locale.lua`, ready for translations
- Object names are read from your game client from each object's recipe and item, so hover and in range work in any client language
- The in-range check pauses in combat; whatever the game hides from AddOns (secret values) is skipped, never read
- The AddOn never changes a game setting: the soft target works only when you switched the interact key on yourself (or play with a gamepad), and the nameplates only for the nameplates you show
- TomTom is optional
- The AddOn shares a small piece of code with the other Jim's Forever AddOns, so with one of them or several you get, once:
  - A minimap button "Jim's Forever AddOns" (an orange J): a click opens their overview page in the settings, a right-click a menu of their settings pages; drag it around the minimap's edge, or let MinimapButtonButton collect it. "Show minimap button" on the overview page (`Esc -> Options -> AddOns -> Jim's Forever AddOns`) hides it
  - One login line in place of a line per AddOn, for example `[JFA] Jim's Forever AddOns: ForeverCampFeatures v1.4.0 loaded` (with several of them: how many, and `[versions]` to click)
  - `/jfa`, the list of them with their versions

## Bugs and ideas

Please report them on GitHub, not in the comments, so nothing gets lost:

- A bug: [bug report](https://github.com/matejkadlec/forever-addons/issues/new?template=bug_report.yml) (the AddOn's version (`/jfa` prints it), the game's version, what happened, and the output of `/fcf debug` when it is about finding objects)
- An idea: [feature request](https://github.com/matejkadlec/forever-addons/issues/new?template=feature_request.yml)

## License

All Rights Reserved, Copyright (c) 2026 Matěj Kadlec, see `LICENSE`. You may download the AddOn and use it in your own game client; copying, changing, redistributing or republishing it needs the author's written permission. Source: https://github.com/matejkadlec/forever-addons
