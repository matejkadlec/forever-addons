# Forever PvP Gearing

For **WoW: Forever**. It picks the next PvP reward to aim for and tells you what is missing for it.

**This version works in the chat only:** the window comes later.

- `/fpg plan` shows your next PvP reward, what it costs, what is missing, about how long that takes, and the five purchases after it
- `/fpg pin <item>` makes a reward your aim until you buy it, `/fpg unpin` lets the plan choose again, `/fpg skip <item>` leaves a reward out (again: brings it back). Write the item's name or a part of it, or Shift+click it into the chat
- `/fpg games` lists your last battlegrounds and what each gave you, `/fpg rates` what each battleground gives you a game and an hour. After each battleground one line in the chat says what it gave
- `/fpg weights` lists what can value your items and chooses it, `/fpg trinket` turns "Buy the PvP trinket first" on or off (both are also in the settings)
- `/fpg prices` lists what every PvP reward of your class costs, in Honor, marks and gold, and who sells it. The prices come with the AddOn and are confirmed at the vendor: open the PvP vendors of your faction once and the list says "confirmed". When a vendor asks another price, that one counts from then on, and the chat tells you once
- It notices when you buy a PvP reward or use a seal, and tells you in the chat
- It remembers for each character the Honor, marks, rank, PvP gear and last 500 battlegrounds you have. Open your bank once so that marks and gear kept there count too
- `/fpg debug` prints your PvP rank and Rank Points, your Honor, your marks of honor (in your bags, and with your bank), the rewards you own, what the game tells about a battleground and which AddOn restrictions the game has in force
- `/fpg on` and `/fpg off` enable and disable the AddOn, `/fpg` or `/fpg help` shows the commands
- Settings: `Esc -> Options -> AddOns -> Jim's Forever AddOns -> PvP Gearing`

It only reads: it never buys, queues or uses an item for you.

## How the plan chooses

1. **What a reward is worth.** With the [Pawn](https://www.curseforge.com/wow/addons/pawn) AddOn it is Pawn's value by one of your scales: one with "PvP" in its name if you have one, else your first. Without Pawn it is the item's stats by built-in weights for your class. Only those for hunters come from a player's own weights, the others are estimates, and the plan says so
2. **What it adds.** Its worth less that of the item you wear in that slot. A set bonus it completes counts too, and one you lose by replacing a piece is taken off. An epic piece is the blue one and its seal
3. **What it takes.** The hours of battlegrounds until you can pay it, from what your own games gave you, or until your rank allows it, whichever is longer. Queues count
4. **The aim** is what adds the most for its time. Up to three pieces of a set are also weighed together, because two pieces and their bonus can beat each one alone, and so is a blue piece with its seal
5. **The PvP trinket comes first**, because no stats show what it is worth. With that setting off the plan leaves the trinket out, unless you pin it
6. **While the aim waits for a rank**, something else goes first if it is worth more than the delay it causes. When your Honor is nearly full and would be lost, the best thing you can buy now goes first

Until you have played three battlegrounds to their end with the AddOn the times are not known, and the order goes by what a reward adds for its Honor. A battleground you have not played three times yet counts with the average of your games and an estimate of its marks.

Not counted: gear in your bags other than PvP rewards, the set bonuses of other gear you wear, and limits such as the most hit that is useful.

Bugs and ideas: [GitHub issues](https://github.com/matejkadlec/forever-addons/issues). All Rights Reserved, see `LICENSE`.
