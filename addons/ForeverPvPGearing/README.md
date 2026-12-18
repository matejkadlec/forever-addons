# Forever PvP Gearing

For **WoW: Forever**. It will pick the next PvP reward to aim for and tell you how to get it.

**This version is only the groundwork:** there is no plan and no window yet.

- `/fpg prices` lists what every PvP reward of your class costs, in Honor, marks and gold, and who sells it. The prices come with the AddOn and are confirmed at the vendor: open the PvP vendors of your faction once and the list says "confirmed". When a vendor asks another price, that one counts from then on, and the chat tells you once
- It notices when you buy a PvP reward or use a seal, and tells you in the chat
- It remembers for each character the Honor, marks, rank and PvP gear you have. Open your bank once so that marks and gear kept there count too
- `/fpg debug` prints your PvP rank and Rank Points, your Honor, your marks of honor (in your bags, and with your bank), the rewards you own and which AddOn restrictions the game has in force
- `/fpg on` and `/fpg off` enable and disable the AddOn, `/fpg` or `/fpg help` shows the commands
- Settings: `Esc -> Options -> AddOns -> Jim's Forever AddOns -> PvP Gearing`

It only reads: it never buys, queues or uses an item for you.

Bugs and ideas: [GitHub issues](https://github.com/matejkadlec/forever-addons/issues). All Rights Reserved, see `LICENSE`.
