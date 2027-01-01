# Changelog: Forever PvP Gearing

## 1.9.1

- Internal: a comment in the code

## 1.9.0

- Gear that Honor does not buy is no longer hidden far down the list. A green line below your aim names it, for example "Also worth getting: Don Julio's Band and 3 more". Point at it to see all of them, click it to go there
- That gear now stands by where it comes from: for reputation, for Reals, from quests, each with the best first
- A reward for reputation says the standing it needs, how much reputation is left, who sells it, where and for about how much. `Show the way` works for these vendors too
- Select one to see about how many battlegrounds it takes, by the reputation your own games give you. The AddOn counts that from now on, so the number comes after three games there
- A ring or trinket is compared with both of those you wear
- Gear that is not worth it for you is folded at the end of the list, each with the reason, for example "4.1 less than your Signet Ring"
- New in the list: the staff, dagger, mace and axe of the Alterac Valley vendors, the Harpy Hide Quiver and Gnoll Skin Bandolier for hunters, and trinkets of the Warsong Gulch and Darkspear Islands vendors
- Six pieces the vendors do not offer are gone from the list: mail for Alliance shamans and plate for Horde paladins from Arathi Basin
- Prices of rewards for reputation now count the 10% you save from Honored on, and correct themselves when you open the vendor's window

## 1.8.2

- Fixed: at login the chat told you to hand in your Field of Honor week although it was not finished. It now says what is left, for example "week 9 is not finished yet: 0 of 200 enemy players killed in Alterac Valley", and names who takes the quest only once it is finished
- Week 9 of Field of Honor is known now: 200 enemy players killed in Alterac Valley, for 300 Honor and 1,000 Rank Points. The Quests tab shows it, and the advice says that Alterac Valley counts for it

## 1.8.1

- Handing in marks is now a part of the plan. Below your aim you see your fastest way to Honor, such as "Fastest Honor for you: Warsong Gulch, and hand in every 3 marks (about 1,585 an hour)". It compares each battleground, its marks counted, with playing all four for 3 marks of each, by your own games. Point at the line to see them side by side
- Below it stands which marks to hand in now, for how much Honor and where. Click it for the way. Marks for a later purchase are offered too when your games until then bring them back anyway. The marks your aim needs are never offered, and no purchase of your plan comes later by it
- The time until you have the Honor counts the marks you hand in, so it is often shorter
- From 27 marks of a battleground on it tells you to hand in 3 before the next game there would be lost
- When your aim waits for its rank, it says that handing in marks brings no Rank Points
- What a turn-in pays counts your Legacy perk For Great Honor
- The Battlegrounds tab, `/fpg plan`, the alert and the marks at the top say the same

## 1.7.1

- The Battlegrounds tab shows its numbers from your first game on, instead of `?` until the third. Numbers from fewer than 3 games are grey, and the row's tooltip says that they will still change a lot. A battleground you have not played shows `-`
- A `?` now stands only where none of your games tells the number, mostly because every one ended at a cap, for example the Honor cap. The row's tooltip then says which
- `/fpg rates` shows the same numbers from the first game on
- Alterac Valley gives no Rank Points, won or lost, and the AddOn now says so: in the table, in the list of your games and in `/fpg rates`. When your aim still waits for a rank, the advice and the plan name the best of the other battlegrounds
- Fixed: marks handed in right after a battleground could cost that game the Rank Points the server told late

## 1.6.4

- Fixed: the window showed "item 272712" and other numbers in place of the rewards' names after a login, until you clicked one, and sometimes again when you opened it the next time. The names now come by themselves, and once known they stay, also for your next login. Until a name is there you see "Loading..."
- The tracker, the alerts and the settings page show names the same way. An alert waits a moment for the name of its item
- `/fpg pin` and `/fpg skip` find an item by its name also when the game has just dropped it from its memory

## 1.6.2

- Internal: a note for the developers, nothing changes in the game

## 1.6.1 (replaces 1.6.0)

- The Quests tab no longer leaves out "Control Four Bases" when you did "The Battle for Arathi Basin!" below level 50: it stands there with "may need the level 50 quest", since it is not known whether yours counts
- The tooltip of marks to exchange tells what the first turn-in pays and what each one after it does. It gave the first one's reputation for all of them
- The lines you opened on the Quests tab are closed again when you open the window anew

## 1.6.0

- New tab "Quests": every PvP quest your character can take, with what to do, who has it and where, what it pays and how it stands. Field of Honor with all ten weeks, the quests that take marks for Honor, those of Alterac Valley, Arathi Basin and Darkspear Islands, and what you have done. Click one for the way, Shift+click links it
- The plan keeps one line for the Field of Honor week, and only while there is really one to do: "Field of Honor: week 8 is open (Quests tab)"
- Fixed: in Europe a Field of Honor week was named a week too early
- The Battlegrounds tab says what to do with marks your plan does not need while your reward still lacks Honor: "Exchange 6 Arathi Basin marks for 200 Honor Points at Alliance Brigadier General (Stormwind)". Its tooltip tells how much time that saves you. The plan, the marks' tooltip and the alert at 28 marks now say the same
- `/fpg debug` no longer says that the calendar names no Call to Arms when it has not asked for its events yet

## 1.5.0

- The Battlegrounds tab names this week's Call to Arms, the battleground that gives more Honor and Rank Points: in the line that says what to queue for, and by a mark in the table whose tooltip tells until when. What it advises does not change by it: the marks you lack first, then the Honor an hour your own games gave
- "Your last 20 games" shows your place in your own team, in a column "#" after Damage and one after Healing: 1 is the most. Point at a place to see of how many. Games from before this version have none, since only your own numbers were kept
- The window is a little wider, so the column "Deaths" is no longer cut off. A long line above the battlegrounds' table moves the table down instead of running into it

## 1.4.13

- With `With queue time` on, a battleground whose queue was never read no longer looks better than the others: its Honor an hour counts the average wait of your other battlegrounds. Such a number is marked, "~750", and the row's tooltip says why. The line that says what to queue for and `/fpg rates` count the same way
- The plan does too: it counted too much Honor for a game in such a battleground, so its hours can be longer now
- When no queue was read in the games shown, the tooltip of `With queue time` says so

## 1.4.12

- "Bought together" is gone from the window: when your aim is two or three pieces, each one shows its own price and rank, and the heading says why there are several, "Your aim (both for the set bonus)". The same goes for the purchases under Next
- The details of such a piece say that the bars count for both pieces, and that you can buy them one at a time. So does the plan's line on an item's tooltip: "... to go for both pieces"
- A weapon's price no longer runs out of its row: it is shortened when it is too long ("10 DI Marks + 12,000 Honor")

## 1.4.11

- Internal: a comment in the settings code the AddOns share

## 1.4.10

- A reward you pinned no longer holds back a purchase that takes nothing from it: with your Honor nearly full, what you can buy goes first when the pinned reward's Honor is left and it uses none of the marks that one needs, also while you still lack some of those marks. Until now your Honor could run into its cap
- What to queue for says "an estimate" until you have played that battleground to its end three times: a game you left early no longer counts as one of the three

## 1.4.9

- A wait in the queue under two minutes is shown in seconds, "34 s" instead of "1 min" or "0 min": in "Your last 20 games" and in `/fpg games`
- A reward that also costs gold, as the PvP trinket does, is no longer called ready to buy while you do not have that gold: the plan, the tracker and the chat name what is left ("50s to go"), and the alert waits for it
- "Also worth getting" no longer lists an item that would make your gear worse now because it breaks a set bonus you have (it read "+-5.0"), and such an item takes no reward out of your plan

## 1.4.8

- Enchants that nobody can have on Forever yet are no longer called the best: those from Zul'Gurub, Molten Core, Ahn'Qiraj and Naxxramas (Falcon's Call, Might of the Scourge, Superior Agility on gloves and others). The Enchants tab, the enchants beside a selected reward and `/fpg enchants` name the best one you can get now
- A slot where only such enchants would help you says "nothing better can be had yet". They come back when their raid opens

## 1.4.7

First release on CurseForge.

- Picks the next PvP reward worth buying for your character and says what is missing for it: the Honor, the marks, the rank, and about how many battlegrounds that takes
- Plans the purchases after it too, by what each reward adds to the gear you wear (your Pawn scale, else built-in weights; set bonuses counted) and the time you need for it. Pin a reward as your aim, or skip one. While your aim waits for its rank, what you can buy without losing its price comes first, so your Honor does not run into its cap: the PvP trinket too, and the blue piece of an epic one whose seal needs a higher rank. A weapon and what you hold in the other hand are weighed together against a two-hander, and nothing that costs more Honor than you can hold is your aim
- Learns what a battleground pays you from your first game in it, and plans with an average game until then: a reward you have most of the Honor and marks for comes before one that only adds more
- Shows what to queue for, and what each battleground gives you: win rate, Honor an hour, Rank Points and marks, from the games you played
- Knows gear that Honor does not buy: for Tarnished Undermine Reals, from quests and for reputation
- Names the open week of the Field of Honor quests with the battleground it asks for, and the marks your plan does not need with what they can be handed in for. What such a quest pays is measured when you hand it in at level 60
- Lists the three best enchants for each slot with their materials and cost, and which of your characters can make them
- Shows all your characters on one tab: the Honor, marks and rank of each as last seen, what is nearly full, and its next reward. Click one to see its plan. A renamed character keeps its battlegrounds, pinned reward and weights
- A small tracker on the screen, and alerts when you can buy your next reward or your Honor or marks are nearly full
- Shows the way to the vendor, highlights your next reward there, and says on the tooltip of every PvP item where to buy it
- The prices of every PvP reward come with the AddOn. If a vendor asks another price, theirs counts from then on and the chat tells you once
- After each battleground the chat says what it gave and what is left for your next reward, with the names written out: "Lost Arathi Basin: +189 Honor Points, +1 Arathi Basin Mark, +25 Rank Points: 843 Honor Points and 10 Arathi Basin Marks to go for ...". A win is green, a loss red, and what is still missing light blue
- Works for every class, Alliance and Horde. It never buys, queues or uses an item for you
- Settings: `/fpg options`
