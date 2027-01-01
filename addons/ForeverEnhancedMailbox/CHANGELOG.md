# Changelog: Forever Enhanced Mailbox

## 1.8.0

- New: a "#" button left of Open All, for players who also use Forever Free Market: its menu lists your picks there, for example "Collect items for Devilsaur Leggings (5): 9 items", and takes only what that pick still needs out of the mail, as few whole stacks as cover it. "Collect items for all picks" does it for all of them. Hover an entry to see what is in the mail
- New: `/fem pick <n>` does the same for the pick with that number, `/fem pick all` for all of them
- Without Forever Free Market the button is grey, and its tooltip says why. The new setting "Show the pick button" hides it

## 1.7.2

- Internal: two comments in the code

## 1.7.1

- New: "Automatically delete empty letters": letters from the game that hold no gold and no item, such as a quest giver's thanks, go by themselves after your mail was collected, also unread ones. Off by default. Mail from players, a GM or the Auction House is never deleted
- Internal: the guide in the AddOn's folder names every setting that is off by default

## 1.6.5

- Internal: the AddOn's folder has a guide for players now (`README.md`), nothing changes in the game

## 1.6.4

- Internal: a comment in the settings code the AddOns share

## 1.6.3

- Internal: one of my other AddOns has a new name in the shared code and the license file, nothing changes in the game

## 1.6.2

- Internal: the two biggest files split into smaller ones; nothing changes in the game

## 1.6.0

- Settings per character: the settings page has "Settings for" at the top, where a character can get settings of its own, for example another "Keep free bag slots" for your bank character. Without them everything stays as it was, for all characters
- Defaults asks first, leaves the Enable switch alone and can be undone; Import and Export copy settings to another character or as text; every tooltip names the default, and a greyed setting says why it does not count now
- New: "Right-click the arrow" starts Collect gold, Collect items or Collect gold and items at once, without the menu. Nothing by default, as before
- New: "Play a sound when a collection ends", also for the one that starts by itself when the mailbox opens. Off by default
- New: "Show the selection boxes on the mail rows" can be switched off: the boxes and Collect selected are gone then
- Clearer names: "Wait for the next mails when the inbox holds more than it shows" (was "Go on after the inbox refreshes") and "Show the click hints in mail tooltips" (was "Show the Shift+click hint in mail tooltips")
- `/fem help` lists what does something first, then the commands that set an option, and says which mails a collection takes

## 1.5.28

- Fixed: with several identical mails and one of them ticked, Collect gold, Collect items or Collect gold and items could move the tick to a mail you had not ticked when you stopped it, and the next Collect selected took that one. The ticks of mails with the same sender and subject as what the collection took now go when it ends; the ticks of all other mails stay where you set them

## 1.5.27

- Fixed: Collect selected could in rare cases take an identical mail you had not ticked when you ticked the same mails again before the server's late answer showed. While that answer may still come and another mail looks like one you ticked, Collect selected now asks you to try again a little later (a minute at most), and the ticks go when the late mail leaves
- Fixed: after Collect selected took the only mail shown, a mail that looks the same in the next inbox list could show up ticked
- Fixed: after you stopped a collection, a tick could move to an identical mail above it while the inbox still showed the mail taken last
- The chat line and `/fem debug` no longer say "taking had no effect" for identical mails that were left alone: they say that these were not tried, and why

## 1.5.23

- Fixed: with several identical mails, Collect selected could in rare cases take one you had not ticked, when the server answered an earlier one very late. When a mail does not empty after four tries, the mails identical to it now stay in the inbox and lose their tick, so your next click takes none by mistake: tick them again once the inbox has caught up. The same goes for the mail a collection was at when you stopped it before the inbox showed the answer
- Fixed: when your bags reached the free slots limit while the inbox still showed the last item, the chat line left that item out and named it as left. The collection now waits some seconds for it, and says so when the server never answered
- Fixed: the chat line could leave out gold you had received, or count gold or an item that stayed in the mail, when new mails pushed that mail out of a full inbox
- Fixed: Collect selected could name gold or an item you had received as not taken when the inbox went on listing it for a long time

## 1.5.15

- Fixed: the recipient list on Send Mail showed a name the way you had typed it when it starts with a letter such as ö, é or a Cyrillic one, or when you typed it in capitals. It is now written as the game writes names
- Fixed: a character of yours that never logged in with the AddOn could be missing from the recipient list when its name starts with ß or Ÿ
- Fixed: a Lua error at login when the saved recipient list was damaged

## 1.5.14

- Fixed: when the inbox got its next list while a collection was running, the chat line could count too few mails or leave out gold or an item you had received
- Fixed: Collect selected could take from a mail you had not ticked when new mails came in above it. If it cannot tell new mails from the ticked ones, or a ticked one is no longer in the list, it now stops and says so
- Fixed: a collection stopped right after a take could name that item as left although you had it

## 1.5.11

- Internal: preparation for moving settings between characters, nothing changes in the game

## 1.5.7

- Internal: preparation for settings per character, nothing changes in the game

## 1.5.6

- Fixed: a collection could leave items or gold in the mailbox although they could be taken. One refused item no longer keeps the same item in your other mails back, and what the server refuses or shows late is tried again before the collection ends
- Fixed: attachments the game has not loaded yet no longer count as nothing left: the collection waits for them for some seconds
- When something stays in the mailbox, the chat line says how many items and why
- `/fem debug` shows for each mail still there why the last collection left it

## 1.5.2

- Internal: the license file lists the libraries in my other AddOns too, nothing changes in the game

## 1.5.1

- The minimap button's tooltip names its clicks LMB and RMB

## 1.5.0

- New: a mail with gold and nothing else gets the subject "gold" by itself, so you can send it at once. A subject you typed is never changed, and an item you attach later still gives the mail its name. Switch it off on the Send Mail tab of the settings

## 1.4.3

- This changelog is new: from now on it lists what changed in every version, and it comes with the download

## 1.4.2

- Internal: preparation for automatic updates on CurseForge, nothing changes in the game

## 1.4.1 (released 2026-12-16)

First release on CurseForge.

- Collects the items and the gold of your mail by itself when you open the mailbox; each part can be switched off
- An arrow next to Open All opens a menu: collect only gold, only items, both, or only the mails you tick
- Keeps as many bag slots free as you want (5 by default), and takes only from the mail types you choose, for example only expired auctions
- Never touches cash on delivery mail, and never deletes or returns a mail
- Colors the mails by the days they have left, so you see what is about to expire
- A list on Send Mail with your other characters and the players you mailed last
- Settings: `/fem options`
