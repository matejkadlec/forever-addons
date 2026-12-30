# Changelog: Forever Spec Bars

## 1.0.14

- After a spec swap a macro always comes back to its slot, also when the game has put a newly taught spell there by itself. That spell goes, and so does a copy of it in another slot when its macro is back on your bars. Before, the macro was forgotten and the spell could be on your bars twice
- You can keep a different macro in the same slot for each spec
- When you have put something else into a macro's slot, that stays, and the macro is no longer forgotten: the chat says once that it waits, `/fsb status` lists it, and it comes back at a later swap when the slot is free

## 1.0.10

- Internal: only the texts that describe the AddOn changed, nothing changes in the game

## 1.0.9

First release on CurseForge.

- After you swap your talent spec, a macro whose spells only your other spec knows leaves your action bars. It comes back to its slot when you swap back
- Never in combat, and macros with a spell you can cast now or without any spell stay where they are
- `/fsb undo` puts back what it took off last, `/fsb off` puts back everything (your other characters get theirs at their next login), `/fsb status` lists what it holds
