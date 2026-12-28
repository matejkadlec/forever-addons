# Reusable Workflows

The repository's shared rules live in [AGENTS.md](AGENTS.md) and the nearest nested guide. Claude Code sessions also read [CLAUDE.md](CLAUDE.md), which imports `AGENTS.md`. This file is an index of how the common tasks are done; every rule it names is defined in those guides, not here.

## Deliver Jira work (skills)

The delivery skills live in [`.claude/skills/`](.claude/skills/) and take every rule from [docs/ai-development-flow.md](docs/ai-development-flow.md):

- `flow1` [`local`|`cloud`]: take a batch of To Do tickets from `FRV` and deliver it
- `flow2` [`local`|`cloud`]: turn a task description into `FRV` tickets and deliver them
- `qa1` / `qa2`: the maintainer's answer to an in-game test of a gated change (gold or items through a call or flow not verified in game, or a test he asked for): merge it, or revise it
- `finalize-pr <n>`: the independent review by the read-only [`pr-reviewer`](.claude/agents/pr-reviewer.md), the fixes, the merge, the feed deploy check, and the cleanup of the branch and worktree

The steps below are what those skills do, for work done without them.

## Deliver a change (ticket to merge)

1. **Ticket:** find or create the FRV ticket, label it, give a new one its priority ([docs/ai-development-flow.md](docs/ai-development-flow.md#issues)), move it to In Progress ([Issue Tracking](AGENTS.md#issue-tracking-jira)). Jira tools missing at session start: wait and retry each minute
2. **Worktree:** a branch named after the ticket, in its own worktree from a fresh `origin/master` ([Branches and Worktrees](AGENTS.md#branches-and-worktrees))
3. **Implement:** follow the [Development Workflow](AGENTS.md#development-workflow) and the nearest nested guide
4. **Check:** `luac5.1 -p` on every changed Lua file, `tests/run.sh` ([tests/README.md](tests/README.md)), the version bump of every changed AddOn, the tests and documents the change owes ([Tests and Documentation](AGENTS.md#tests-and-documentation))
5. **Sync** the changed AddOns into the game, unless another piece of work on the AddOn is in flight: then the sync comes from `master` after the merge ([Sync](AGENTS.md#sync)). Classify the change: his test before the merge (only the two gated cases), an optional test, or nothing to test ([In-Game QA](AGENTS.md#in-game-qa))
6. **Pull request:** title starts with the ticket key and links the ticket; move the ticket to In Review
7. **Independent review:** the first round reads the whole diff, a later one only the diff since the last reviewed head; fix the P1s and P2s; a round with none is final, and its P3s go into one follow-up ticket or are dropped. Then merge your own pull request once the review has passed and the checks are green ([Pull Requests and Code Review](AGENTS.md#pull-requests-and-code-review)); the second of two open pull requests of one AddOn merges `origin/master` in first, a gated change waits for the maintainer's answer first; move the ticket to Done and sync `master`'s copy of the AddOn
8. **Clean up:** delete the remote branch unless GitHub already did, remove your worktree, delete the local branch, `git fetch --prune`; withdrawn work records the branch's tip SHA on the ticket first ([Branches and Worktrees](AGENTS.md#branches-and-worktrees))
9. **End the response** with What changed, What to test, Verification and Tickets ([Communication Rules](AGENTS.md#ending-a-response))

## Take in a GitHub issue

When the maintainer asks: read the issue (its form's AddOn, versions, steps, errors), create its FRV ticket with the AddOn's label and the issue's URL, comment the key on the issue, and deliver the ticket as above with `Closes #<n>` in the pull request ([GitHub Issues](AGENTS.md#github-issues)). A duplicate or a question is answered and closed on GitHub, without a ticket.

## Verify an API

1. Clone or update `untracked/wow-ui-source` (`forever` branch, [Core Rules](AGENTS.md#core-rules))
2. Search `Interface/AddOns/Blizzard_APIDocumentationGenerated/` for the function or event; check `Camelot/` overrides before `Mainline/`
3. Read its flags: `SecretWhen...` / `SecretReturns` need `issecretvalue` guards, `HasRestrictions` means user actions only and never in combat
4. Not found: treat it as unsupported and say so
5. Record a finding other AddOns will need in [docs/forever-api-notes.md](docs/forever-api-notes.md) ([docs/AGENTS.md](docs/AGENTS.md))

## Change a first-party AddOn

Read [addons/AGENTS.md](addons/AGENTS.md) (and [addons/ForeverFreeMarket/AGENTS.md](addons/ForeverFreeMarket/AGENTS.md) for ForeverFreeMarket, [addons/ForeverCraftQueue/AGENTS.md](addons/ForeverCraftQueue/AGENTS.md) for ForeverCraftQueue, [addons/ForeverEnhancedMailbox/AGENTS.md](addons/ForeverEnhancedMailbox/AGENTS.md) for ForeverEnhancedMailbox, [addons/ForeverGamepadRebind/AGENTS.md](addons/ForeverGamepadRebind/AGENTS.md) for ForeverGamepadRebind, [addons/ForeverPvPGearing/AGENTS.md](addons/ForeverPvPGearing/AGENTS.md) for ForeverPvPGearing, [addons/ForeverSpellTimers/AGENTS.md](addons/ForeverSpellTimers/AGENTS.md) for ForeverSpellTimers, [addons/ForeverCampFeatures/AGENTS.md](addons/ForeverCampFeatures/AGENTS.md) for ForeverCampFeatures, [addons/ForeverSpecBars/AGENTS.md](addons/ForeverSpecBars/AGENTS.md) for ForeverSpecBars). Keep the chat, slash command and settings panel conventions; everything settable by slash command is also in the panel. Bump `## Version:`, update the AddOn's own `README.md`, where it has one, when what the player sees or does changes and the inventory when files, modules or shared functions are added, removed or renamed ([Tests and Documentation](AGENTS.md#tests-and-documentation)), sync.

## Add a first-party AddOn

Name, shortname, required `.toc` fields (`## X-License: All Rights Reserved` among them; a copy of the root `LICENSE` in its folder once it is released on its own), icon, settings panel and slash command as in [addons/AGENTS.md](addons/AGENTS.md). Add its short row to the inventory in [AGENTS.md](AGENTS.md) (what goes beyond it into a guide of its own, `addons/<AddOn>/AGENTS.md` with its `CLAUDE.md` and its Guide Map row), to the icon and slash command lists in the nested guide and to `README.md`, and give it its label in Jira and on GitHub, its option in both issue forms and in the labeler ([AddOn Labels](AGENTS.md#addon-labels)); `tests/run.sh` checks the forms and the labeler. A new AddOn needs a game restart, not `/reload`; it is merged after the independent review, with an optional What to test ([In-Game QA](AGENTS.md#in-game-qa)).

## Fix or add a backported AddOn

Read [backports/AGENTS.md](backports/AGENTS.md): conservative compatibility fixes, original name, commands and style kept, license respected, `.toc` attribution marked. Record the port change in that guide's port details; the root `README.md` (`Ported AddOns`) changes only when its short line becomes wrong. A new backport keeps its license file in its folder (README, Licenses) and gets its label and issue form options like a new first-party AddOn ([AddOn Labels](AGENTS.md#addon-labels)).

## Change the feed service

Read [services/forever-market-feed/AGENTS.md](services/forever-market-feed/AGENTS.md). A merge deploys the server: wait for the pull request's `Checks` run, and after the merge check the workflow run and report a failure. A record format change is made in ForeverFreeMarket and in the service together.

## Sync AddOns into the game

`scripts/sync-addons.sh <AddOnName> [...]` after every change to AddOn files, from a worktree with `ENV_FILE=<main checkout>/.env.sync-addons`; while another piece of work on the AddOn is in flight, from `master` after the merge instead, and after every merge `master`'s copy ([Sync](AGENTS.md#sync), ONE COPY PER ADDON). Before a build that migrates, repairs or cleans up saved data is synced, the agent copies the AddOn's SavedVariables into the main checkout's `untracked/backups/` ([Sync](AGENTS.md#sync)). A renamed or removed AddOn's old folder is deleted from the game's AddOns folder by hand. Then the bold message: `/reload`, or restart the game when the client must read something again at startup (a new AddOn, files added or removed, a `.toc` field other than the version); a version bump alone needs only `/reload`.
