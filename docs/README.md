# Forever AddOns Documentation

This index names the maintained source for each topic. Jira project `FRV` is the source for tasks and planning.

| Topic | Authoritative document | Holds |
| ----- | ---------------------- | ----- |
| Repository rules for agents | [`../AGENTS.md`](../AGENTS.md) | API verification, coding rules, inventory, automatic sync, which tests and documents a change owes, Jira, worktrees, pull requests and code review |
| Claude Code specifics | [`../CLAUDE.md`](../CLAUDE.md) | What Claude Code sessions need on top of `AGENTS.md`: hooks, Jira tools, worktrees, the reviewer |
| Reusable workflows | [`../SKILLS.md`](../SKILLS.md) | How the common tasks are done, step by step |
| Contributing | [`../CONTRIBUTING.md`](../CONTRIBUTING.md) | For outside contributors: issue first, pull requests, the rules for code in short, checks, the development sync and the Git hooks |
| GitHub issues and labels | [`../AGENTS.md`](../AGENTS.md#github-issues) | The issue forms and their labeler, the AddOn labels shared by Jira and GitHub, how an issue reaches Jira |
| Releasing an AddOn | [`releasing.md`](releasing.md) | The daily `Due releases` workflow: what is new on `master` as a Beta, a Beta of 3 days as the Release; its button, a hotfix for everyone, a hold, a bad Beta; the `Release` workflow behind it and a release by hand with a tag; the CurseForge token and project ID, what to check afterwards, failed runs; the data AddOn Market Data: its schedule and how to stop it, its token, a file by hand, the 30 days |
| AI development flow | [`ai-development-flow.md`](ai-development-flow.md) | Jira intake, batches, claims, checks, publication, the in-game QA handoff and the merge rules behind the skills in `.claude/skills/` |
| First-party AddOn conventions | [`../addons/AGENTS.md`](../addons/AGENTS.md) | Naming and `.toc`, chat messages, settings panels, slash commands |
| ForeverFreeMarket | [`../addons/ForeverFreeMarket/AGENTS.md`](../addons/ForeverFreeMarket/AGENTS.md), [`../addons/ForeverFreeMarket/README.md`](../addons/ForeverFreeMarket/README.md), [`../addons/ForeverFreeMarket/REFERENCE.md`](../addons/ForeverFreeMarket/REFERENCE.md) | Agent inventory; the player's guide; the developer reference: every feature at length and the data format |
| ForeverFreeMarket's Farm tab | [`farm-gold-per-hour.md`](farm-gold-per-hour.md) | Analysis FRV-294 (2026-12-02): what the Farm tab measures and misses, measured gold per kill and per hour by source at level 55 to 60, how far each data source can be trusted, the design and the tickets of the tab |
| ForeverFreeMarket's Invest tab | [`invest-holds.md`](invest-holds.md) | Analysis FRV-285 (2026-12-03): whether holds longer than 24h earn (the backtest by the strict count: none does on 20 days of data), what predicts a price days ahead, the level mix of the market as a proxy for the players' level spread, how far each data source can be trusted, the design of the tab, the gate for a later measurement and the tickets |
| ForeverFreeMarket's introduction | [`foreverfreemarket-introduction.md`](foreverfreemarket-introduction.md) | Analysis FRV-307 (2026-12-08): what a new player meets (every window and tab, key, modified click, slash command and beginner setting of 1.114.0), what a help page, the first-run tour and the tooltips each carry, the help page's sections, the tour's steps (19 since FRV-495), the one help source with the tests that keep it complete, the tickets and their order for the release |
| ForeverCraftQueue | [`../addons/ForeverCraftQueue/AGENTS.md`](../addons/ForeverCraftQueue/AGENTS.md) | Files, the profession window it hooks, Process queue's steps, saved data |
| ForeverEnhancedMailbox | [`../addons/ForeverEnhancedMailbox/AGENTS.md`](../addons/ForeverEnhancedMailbox/AGENTS.md) | Files, the mail frame it hooks, a collection's steps and stops, the recipient list, the safety rules |
| ForeverGamepadRebind | [`../addons/ForeverGamepadRebind/AGENTS.md`](../addons/ForeverGamepadRebind/AGENTS.md) | Files, why the pad's keybindings did not fire with the Gamepad UI, the rules of Save and Apply, the override keybindings, the window, `/fgr debug` |
| ForeverPvPGearing | [`../addons/ForeverPvPGearing/AGENTS.md`](../addons/ForeverPvPGearing/AGENTS.md) | Files, the reward and enchant data and their generators, the picks not bought with Honor, the saved data, prices and the character's readings, the battleground log, the plan's rules, the line, the alerts and the window, the item tooltip, `/fpg debug` |
| ForeverSpellTimers | [`../addons/ForeverSpellTimers/AGENTS.md`](../addons/ForeverSpellTimers/AGENTS.md) | Files, the tracked spells, the Unsealed Wrath helper and the seal meter, the reminders, moving in Edit Mode, saved data |
| ForeverCampFeatures | [`../addons/ForeverCampFeatures/AGENTS.md`](../addons/ForeverCampFeatures/AGENTS.md) | Files, how an object is found, the hidden channel, the alerts, the waypoints and TomTom's arrow, saved data |
| ForeverSpecBars | [`../addons/ForeverSpecBars/AGENTS.md`](../addons/ForeverSpecBars/AGENTS.md) | Files, when a macro leaves its slot and returns, the safety rules, commands, saved data |
| Backported AddOns | [`../backports/AGENTS.md`](../backports/AGENTS.md) | Backport rules and port details |
| ForeverFreeMarket feed | [`../services/forever-market-feed/AGENTS.md`](../services/forever-market-feed/AGENTS.md), [`../services/forever-market-feed/README.md`](../services/forever-market-feed/README.md) | Rules; setup, server, deploys, backups |
| Forever API behavior | [`forever-api-notes.md`](forever-api-notes.md) | Verified Forever-specific findings: secret values, restrictions, missing APIs, taint |
| Documentation rules | [`AGENTS.md`](AGENTS.md) | Ownership and writing rules for `docs/` |

The root [`README.md`](../README.md) is the short overview for visitors: what each AddOn is and where to get it, installation, feedback through the issue forms, the licenses; [`../CONTRIBUTING.md`](../CONTRIBUTING.md) is the contributors' part.
