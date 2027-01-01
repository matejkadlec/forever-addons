# Forever Enhanced Mailbox

An AddOn for **WoW: Forever** that collects your mail for you, in the default inbox. It also colors the mails that are about to expire, and gives Send Mail a list of your alts and the people you mailed last.

It never pays for a COD mail, never touches mail from a GM, and never returns a mail. It never deletes mail from players; empty letters from the game only if you switch it on.

## First steps

Open a mailbox. About a second later the AddOn collects the items and the gold of your mails by itself, once per visit. Items stop when 5 bag slots are left free; gold needs no slot, so all of it comes.

If you would rather start it yourself, switch off `Automatically collect items when the mailbox opens` and `Automatically collect gold when the mailbox opens` in the settings.

## Collecting

The small arrow right of Open All opens a menu:

| Entry | What it takes |
| --- | --- |
| **Collect gold** | The gold of every mail |
| **Collect items** | The items, until only the free bag slots you keep are left |
| **Collect gold and items** | Both, mail by mail |
| **Collect selected** | Everything in the mails you ticked with the small box on their row in the inbox |
| **Mail types** | Which mails the first three take from: AH sold, won, expired, cancelled, outbid, and other mail |

- While it collects, the arrow is a stop sign: click it to stop
- With bags at the limit, an item that fits whole into a stack you carry is still taken
- The inbox shows up to 100 mails. When the server holds more, the AddOn waits for the next ones and goes on (not for Collect selected)
- One chat line at the end says what was collected, and what is left and why

**For a pick:** the `#` button left of Open All works together with Forever Free Market. Its menu lists your picks from that AddOn's Picks tab, for example `#4 Collect items for Devilsaur Leggings (5): 9 items`, and takes out of the mail only what the pick still needs and you do not have in your bags: its materials, its crafting station, or the units to sell.

- Attachments are taken whole, as few as cover the need. The mail types do not matter here; the free bag slots you keep do
- Hover an entry to see how much of each item is in the mail. When the bags are at the limit, the chat line says what is still missing, and the same entry goes on later
- Without Forever Free Market the button is grey and its tooltip says why. `Show the pick button` in the settings hides it

**Empty letters:** with `Automatically delete empty letters` on (it is off by default), letters from the game that hold no gold and no item, such as a quest giver's thanks, are deleted once the collection has ended, also when you have not read them. A letter that is open waits until you close it, and one chat line says how many went and who sent them. Mail from players, a GM or the Auction House and returned mail always stays. A deleted letter does not come back.

## Inbox and Send Mail

- **Row colors:** green with 3 days or more left, orange with less, red with less than 1 day. The 3 days can be changed
- **Recipients:** the small arrow right of the To box lists your alts on the realm and the last 5 other people you mailed. Click a name to fill it in
- **Gold without a subject:** when you send only gold and type no subject, the subject becomes "gold"
- **Shift+click** on a mail takes everything in it. That is part of the game, and a line in the mail's tooltip now says so

## Commands

| Command | What it does |
| --- | --- |
| `/fem` or `/fem help` | Shows the commands |
| `/fem on`, `/fem off` | Switches the AddOn on or off, without a reload |
| `/fem gold`, `/fem items`, `/fem all`, `/fem selected` | Starts a collection while the inbox is open; `all` is gold and items |
| `/fem pick <n>`, `/fem pick all` | Collects what the pick with that number, or every pick, of Forever Free Market needs |
| `/fem stop` | Stops the collection, or the deleting of empty letters |
| `/fem clear` | Unticks every mail |
| `/fem keep <n>` | Sets how many bag slots stay free, 0 to 20 |
| `/fem types` | Lists the mail types |
| `/fem type <type> <on\|off>` | Switches one: `sold`, `won`, `expired`, `cancelled`, `outbid` or `other` |
| `/fem stacks <on\|off>` | Topping up the stacks you carry when the bags are at the limit |
| `/fem refresh <on\|off>` | Waiting for the next mails when the server holds more |
| `/fem options` | Opens the settings |
| `/fem debug` | Prints the inbox as the AddOn sees it, for a bug report |

## Settings

`/fem options`, or `Esc -> Options -> AddOns -> Jim's Forever AddOns -> Enhanced Mailbox`, for all your characters or for one of them, with `Defaults`, `Import` and `Export`. The automatic start, the mail types, the boxes, the row colors, the recipient list, the "gold" subject, the `#` button and the tooltip line can each be switched off there. Four things are off by default: a right-click on the arrow that starts a collection at once, a sound when a collection ends, coloring only the mails that are about to expire, and deleting empty letters. Every setting has a tooltip.

## Good to know

- Only the free slots of your backpack and your normal bags count, not those of a quiver, a soul bag, a profession bag or the reagent bag
- An item the game refuses, for example a unique one you already carry, is tried again a few times and then stays in the mail. The chat line says so
- Mails that look exactly the same cannot always be told apart. When that happens they lose their tick, so nothing you did not tick is taken: tick them again
- The level and class of a recipient show once the game has told them to the AddOn, until then the list says "(unknown)". An alt of the other faction may be listed until you log in with it once
- The AddOn shares a small piece of code with the other Jim's Forever AddOns: one minimap button "Jim's Forever AddOns" (an orange J; click: their overview page, right-click: a menu of their settings), one line at login, and `/jfa`, the list of them with their versions. `Show minimap button` on the overview page hides the button

## Bugs and ideas

Please report them on GitHub, not in the comments, so nothing gets lost:

- A bug: [bug report](https://github.com/matejkadlec/forever-addons/issues/new?template=bug_report.yml), with the AddOn's version (`/jfa` prints it), the game's version, what happened and the output of `/fem debug` with the mailbox open
- An idea: [feature request](https://github.com/matejkadlec/forever-addons/issues/new?template=feature_request.yml)

## License

All Rights Reserved, Copyright (c) 2026 Matěj Kadlec, see `LICENSE`. You may download the AddOn and use it in your own game client; copying, changing, redistributing or republishing it needs the author's written permission. Source: https://github.com/matejkadlec/forever-addons
