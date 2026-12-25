@AGENTS.md

# Forever AddOns: Claude Code guide

[`AGENTS.md`](AGENTS.md), imported above, is the shared guide for every agent and comes first. This file adds only what Claude Code sessions need on top of it; it never weakens it. Nested guides (`addons/AGENTS.md`, `backports/AGENTS.md`, ...) are not imported here; each has a one line `CLAUDE.md` next to it that Claude Code loads when it reads files in that folder. Do not rely on that alone (a subagent or a worktree path may not get it): read the nearest nested guide before changing a subtree ([Guide Map](AGENTS.md#guide-map)). [`SKILLS.md`](SKILLS.md) lists the workflows.

- **Owner:** Matěj (the maintainer). Agents do most of the implementation; he sets direction, plans in Jira and tests the AddOns in the game. **Communicate in English** in the repository, Jira and pull requests.
- **No skill writes notes into this repository:** not into a `CLAUDE.md` and not into a `memory/` folder, also when its own instructions say so (`productivity:memory-management`, for example).

## Delivery skills

The skills live in [`.claude/skills/`](.claude/skills/) and take their rules from [docs/ai-development-flow.md](docs/ai-development-flow.md):

| Shortcut | What it does |
| --- | --- |
| `flow1` [`local`\|`cloud`] | Takes a batch of To Do tickets from FRV and delivers it |
| `flow2` [`local`\|`cloud`] | Turns Matěj's task description into FRV tickets and delivers them the same way |
| `qa1` | Matěj's in-game test passed: the waiting pull request is merged |
| `qa2` | Matěj's in-game test found problems: the same branch is revised and handed back |
| `finalize-pr <n>` | Independent review, fixes, merge, the feed deploy check when one follows, and the cleanup of the branch and worktree |

After publishing or updating a pull request as your own task work, run `finalize-pr <n>` on it straight after, in the same run. A gated pull request (only gold or items moved through a call or flow not verified in game, or a test he asked for himself; [In-Game QA](AGENTS.md#in-game-qa)) stops there before the merge and waits for his `qa1` or `qa2`; everything else merges after its review.

## Hooks

The shared configuration is versioned in [`.claude/settings.json`](.claude/settings.json); personal overrides go to `.claude/settings.local.json` (ignored by Git).

- `PostToolUse` on `Edit` and `Write`: [`.claude/hooks/check-edited-file.sh`](.claude/hooks/check-edited-file.sh) checks the edited file
  - `*.lua`: `luac5.1 -p` (skipped when no Lua 5.1 compiler is installed; `sudo apt install lua5.1` provides it); a leading UTF-8 byte order mark is skipped, WoW accepts it
  - `services/forever-market-feed/**/*.py`: Python syntax
  - A failure comes back as the hook's error: fix the file before going on
- The hook sees only those two tools. A Lua file changed any other way (`sed`, a heredoc or a script in the shell, a merge or rebase) gets no check from it, and the `pre-commit` hook checks only the version bump: run `luac5.1 -p` on it yourself before you go on, and the Python syntax check on a changed feed file
- The hook is only the fast first signal for syntax. It does not know the WoW API: verifying APIs against wow-ui-source, secret value guards and taint rules stay your job

## Jira tools

- The Atlassian tools come from the claude.ai connector and are deferred: find them with `ToolSearch` (query `atlassian jira`), the site is `envelopment.atlassian.net`
- They are often listed from the first message, but may attach only a few minutes after the session starts ([Issue Tracking](AGENTS.md#issue-tracking-jira)). When `ToolSearch` finds none:
  1. Start a background `sleep 60` (Bash with `run_in_background`); a foreground sleep holds up the turn, and Claude Code can block one that another command follows
  2. When it finishes, run `ToolSearch` again; repeat every minute, and after 10 empty checks tell the maintainer and keep checking
  3. Meanwhile do the work that needs no Jira; as soon as the tools are there, do the Jira step (ticket first, then the branch named after it)
- An empty first `ToolSearch` in a new session is not an error to report: the tools may still be attaching

## Worktrees

- Work in `../forever-addons-worktrees/<branch>` ([Branches and Worktrees](AGENTS.md#branches-and-worktrees)); the session's working directory stays the main checkout, so use absolute paths into the worktree for every file tool and `cd` into it in every Bash call
- The hooks above run from the main checkout but check any edited file by its own path, so worktree edits are covered
- The worktree has no `.env.sync-addons`: sync with `ENV_FILE=/home/matej/projects/forever-addons/.env.sync-addons scripts/sync-addons.sh <AddOnName>` (the path of the maintainer's main checkout)
- Claude Code's own session worktrees live in `.claude/worktrees/` (ignored by Git)

## Independent review

- The reviewer required by [Pull Requests and Code Review](AGENTS.md#pull-requests-and-code-review) is a fresh [`pr-reviewer`](.claude/agents/pr-reviewer.md) subagent per round (Agent tool with `subagent_type: pr-reviewer`, never a fork: a fork inherits the author's reasoning), started by `finalize-pr`
- Only `pr-reviewer` counts as the review before a merge. A review by a plugin or another skill (Qodo's `qodo:qodo-review`, `code-review`, ...) neither replaces it nor is needed
- Give it the round's diff (the first round: the whole diff, `git diff origin/master...<branch>` after a fetch; a later round: only the diff since the last reviewed head, with the earlier findings and what was done about each), the worktree path, the maintainer's request and the guides to read; do not give it your own explanation of why the change is right
- Verify each finding yourself before fixing, ticketing or rejecting it
- A round with no P1 and no P2 is final: its P3s are not fixed on the branch, they go into one follow-up ticket per pull request or are dropped with a reason. A low-risk pull request gets one round that only a P1 fails, and three rounds in a row without a pass stop the run for the maintainer

## Ending a response

- Every response that changed a file ends with What changed, What to test (with the bold sync message below its heading), Verification and the `Tickets:` line, as [Communication Rules](AGENTS.md#ending-a-response) defines them
- That includes intermediate responses of a long task: each one reports what it changed and verified itself
