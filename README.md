# Forever AddOns Collection

![WoW Version](https://img.shields.io/badge/WoW-Forever-blue.svg)
![Language](https://img.shields.io/badge/language-Lua-2C2D72.svg)
[![License](https://img.shields.io/badge/license-All%20Rights%20Reserved-red.svg)](#-licenses)

13 AddOns made for **World of Warcraft: Forever**, plus two popular AddOns ported to it.

- Each one works on its own, so take only what you like
- Their settings are together under `Options -> AddOns -> Jim's Forever AddOns`, or behind the orange **J** at the minimap

**[📥 All of them on CurseForge](https://www.curseforge.com/members/jim_morioriarty/projects)** · [⚙️ Installation](#️-installation) · [🐞 Report a bug](https://github.com/matejkadlec/forever-addons/issues/new?template=bug_report.yml) · [✨ Suggest an idea](https://github.com/matejkadlec/forever-addons/issues/new?template=feature_request.yml)

---

## 💰 Gold and professions

### Forever Free Market

Records the Auction House over time and tells you what is worth crafting, buying and selling.

- A plan for your gold: what to craft, what to flip, what to buy for it
- Tabs for buying, selling and cancelling, and a sniper that buys below your price
- Which recipes to learn, where to farm, which gear on the Auction House is an upgrade

[**CurseForge**](https://www.curseforge.com/wow/addons/forever-free-market) · [Guide](addons/ForeverFreeMarket/README.md) · `/ffm` · needs [ForeverArtisan](https://www.curseforge.com/wow/addons/foreverartisan)

### Forever Craft Queue

A crafting queue across all your professions, right in the profession window.

- Queue what you want to make, then craft it row after row, one press per row
- Shows which materials are missing, and which of them you can craft yourself

[**CurseForge**](https://www.curseforge.com/wow/addons/forever-craft-queue) · [Guide](addons/ForeverCraftQueue/README.md) · `/fcq`

### Forever Camp Features

Tells you when a camp object is near (an Iron Oven, a Tanning Rack, a forge, a campfire) and where it stands.

- Puts a TomTom arrow on it
- Players who run the AddOn share what they find

[**CurseForge**](https://www.curseforge.com/wow/addons/forever-camp-features) · [Guide](addons/ForeverCampFeatures/README.md) · `/fcf`

### Forever Enhanced Mailbox

Collects your mail for you, in the default inbox.

- Gold, items or both: by itself when you open the mailbox, by mail type, or only the mails you tick
- With Forever Free Market: only what one of your picks still needs
- Colors the mails that are about to expire
- A list of your alts and last recipients when you send mail

[**CurseForge**](https://www.curseforge.com/wow/addons/forever-enhanced-mailbox) · [Guide](addons/ForeverEnhancedMailbox/README.md) · `/fem`

---

## ⚔️ Combat and PvP

### Forever Spell Timers

Countdown bars for the timed spells of your class, for all nine classes.

- Reminds you of a missing buff, the wrong aspect or stance, a dead pet
- Paladins with Unsealed Wrath see the next step of their seal cycle

[**CurseForge**](https://www.curseforge.com/wow/addons/forever-spell-timers) · [Guide](addons/ForeverSpellTimers/README.md) · `/fst`

### Forever PvP Gearing

Picks the next PvP reward worth buying for your character, and says what is missing for it.

- The Honor, marks and rank you still need, and about how many battlegrounds that takes
- Your battleground statistics, the PvP quests and the best enchants

[**CurseForge**](https://www.curseforge.com/wow/addons/forever-pvp-gearing) · [Guide](addons/ForeverPvPGearing/README.md) · `/fpg`

### Forever Spec Bars

Keeps your action bars clean when you swap between two specs: the macros of the other spec leave the bars, and come back with it.

[**CurseForge**](https://www.curseforge.com/wow/addons/forever-spec-bars) · [Guide](addons/ForeverSpecBars/README.md) · `/fsb`

### Forever Range Indicator

*Hunter.* A colored marker at your target's nameplate: in range, near the edge, too close or too far to shoot.

[**CurseForge**](https://www.curseforge.com/wow/addons/forever-range-indicator) · [Guide](addons/ForeverRangeIndicator/README.md) · `/fri`

### Forever Tracking Aid

*Hunter.* Switches your tracking to the type of your target: beasts, demons, undead and the others.

[**CurseForge**](https://www.curseforge.com/wow/addons/forever-tracking-aid) · [Guide](addons/ForeverTrackingAid/README.md) · `/fta`

---

## 🖥️ Interface

### Forever Gamepad Rebind

Puts your keyboard layout on a gamepad: a button becomes the second keybinding of what a key does. Nothing you bound yourself is overwritten.

[**CurseForge**](https://www.curseforge.com/wow/addons/forever-gamepad-rebind) · [Guide](addons/ForeverGamepadRebind/README.md) · `/fgr`

<a name="foreverenhancedchat"></a>

### Forever Enhanced Chat

Copy text from the chat with a click, go through your sent messages with the Up and Down keys, and set the text size of the chat input.

[**CurseForge**](https://www.curseforge.com/wow/addons/forever-enhanced-chat) · [Guide](addons/ForeverEnhancedChat/README.md) · `/fec`

### Forever Map Tweaks

Sets the size of your arrow on the world map and the minimap, and of the zone name above the minimap.

[**CurseForge**](https://www.curseforge.com/wow/addons/forever-map-tweaks) · [Guide](addons/ForeverMapTweaks/README.md) · `/fmt`

<a name="foreveranonymousscreenshots"></a>

### Forever Anonymous Screenshots

One command hides player and guild names, player tooltips and the chat for a screenshot. The same one brings them back.

[**CurseForge**](https://www.curseforge.com/wow/addons/forever-anonymous-screenshots) · [Guide](addons/ForeverAnonymousScreenshots/README.md) · `/fas`

---

## 🧩 Ported AddOns

Not on CurseForge as these versions, only here in [`backports/`](backports).

- **Quartz** 3.7.9: cast bars, with a swing timer rewritten for Forever. `/quartz` · [original](https://github.com/Nevcairiel/Quartz)
- **Skada** 2.6.2: damage meter, with ranks and percentages also in combat. `/skada` · [original](https://github.com/zarnivoop/skada)
  - Don't let the CurseForge app update it, that would replace this version

---

## ⚙️ Installation

**With the CurseForge app:** search for the AddOn and install it. New versions come by themselves. Want them some days earlier? Set the AddOn's release type to Beta.

**By hand:**

1. Download a zip from [Releases](https://github.com/matejkadlec/forever-addons/releases), or this whole repository with `Code -> Download ZIP`
2. Copy the AddOn's folder (in the repository's zip it is in `addons/` or `backports/`) into `World of Warcraft/_forever_/Interface/AddOns`, without changing its name
3. Restart the game

## 💡 Feedback

Bugs and ideas go to GitHub issues, also for an AddOn from CurseForge:

- 🐞 [Report a bug](https://github.com/matejkadlec/forever-addons/issues/new?template=bug_report.yml)
- ✨ [Suggest an idea](https://github.com/matejkadlec/forever-addons/issues/new?template=feature_request.yml), for one of these AddOns or for a new one
- ✉️ Would you like an AddOn made for you, or rather talk in private? Write to `info@matejkadlec.cz`. If I like the idea, I may make it for a voluntary donation, otherwise for a fixed price

## 🤝 Contributing

Open an issue first, so that we agree on the change. Everything else is in [CONTRIBUTING.md](CONTRIBUTING.md).

## 🧰 For developers

The AddOns are written with AI agents (Claude Code) and tested in the game by me.

- [`AGENTS.md`](AGENTS.md): the rules the agents follow
- [`docs/forever-api-notes.md`](docs/forever-api-notes.md): what is known about Forever's AddOn API, useful for anyone who writes AddOns for it
- [`docs/`](docs/README.md): everything else, from releases to the development flow

Thanks to [wow-ui-source](https://github.com/Gethe/wow-ui-source/tree/forever), whose `forever` branch is the main reference.

## 📜 Licenses

**My AddOns and the rest of this repository** are All Rights Reserved, Copyright (c) 2026 Matěj Kadlec ([`LICENSE`](LICENSE)). You may download and use the AddOns. Copying, changing or publishing them needs my written permission.

What others made keeps its own license:

- **Quartz:** GPL v2 ([text](backports/Quartz/GPLv2.txt))
- **Skada:** MIT ([text](backports/Skada/LICENSE)); its bundled fonts have [licenses of their own](backports/Skada/media/fonts/README-fonts.md)
- **Libraries in my AddOns:** [LibAHTab](addons/ForeverFreeMarket/Libs/LibAHTab-1-0/LICENSE) and [LibRangeCheck-3.0](addons/ForeverRangeIndicator/Libs/LibRangeCheck-3.0/LICENSE) under MIT, LibStub in the public domain
- **Data shown by Forever Free Market:** drop chances from [Forever Drop Tables](https://github.com/valcheffnet/DropTables) ([CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/)), read only when that AddOn is installed, and Auction House prices from Blizzard's Battle.net API

---

Made with ❤️ for the WoW: Forever community
