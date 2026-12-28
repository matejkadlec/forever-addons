# AI development flow

> **Authority:** how agent sessions take work from Jira and deliver it: intake, batching, claims, checks, publication, the in-game QA handoff and the merge.
>
> **Maintenance:** update together with the skills in [`.claude/skills/`](../.claude/skills/) whenever a rule of the flow or a Jira status or label it relies on changes. [`AGENTS.md`](../AGENTS.md) and [`CLAUDE.md`](../CLAUDE.md) come first: this document and the skills add procedure, they never weaken a rule there.

The shortcuts live in [`.claude/skills/`](../.claude/skills/):

| Shortcut | What it does |
| --- | --- |
| `flow1` [`local`\|`cloud`] | Takes a batch of To Do tickets and delivers it |
| `flow2` [`local`\|`cloud`] | Turns the maintainer's task description into tickets and delivers them the same way |
| `qa1` | His in-game test passed: the waiting pull request is merged |
| `qa2` | His in-game test found problems: the same branch is revised and handed back |
| `finalize-pr <n>` | Independent review, fixes, the merge, the feed deploy check when one follows, and the cleanup of the branch and worktree |

They are entry points into this document, not a second source of truth: every rule here also applies to direct work on a ticket. A batch is one or more tickets delivered on one branch through one pull request.

---

## Jira

### Project facts

- Project `FRV` on `envelopment.atlassian.net`; statuses To Do -> In Progress -> In Review -> Done ([AGENTS.md, Issue Tracking](../AGENTS.md#issue-tracking-jira)). There are no other statuses: do not look for or create any
- The tools may attach only a few minutes after a session starts: while they are missing, wait and retry each minute, as that section says
- Move a ticket by the transition whose target is the wanted status, and read the returned status: it must be the target
- Priority: the Jira field Priority (Highest, High, Medium, Low, Lowest) is set on every ticket. It comes first in the order of the To Do candidates, the board order only within one priority (_Intake and batch selection_, step 3)
- Labels ([AGENTS.md, Issue Tracking](../AGENTS.md#issue-tracking-jira)): the AddOn's label (the table in [AGENTS.md, AddOn Labels](../AGENTS.md#addon-labels), `tooling` for the repository itself, `all-addons` for every first-party AddOn at once), `fable-5.2` (only that model may do it), `in-game-qa` (its pull request waits for the maintainer's test), `decision` (waits for his decision), `runs-alone` (splits or renames files that most other work on its AddOn edits: _Intake and batch selection_, step 5)

### Status model

| Status | Means | Who moves it there |
| --- | --- | --- |
| To Do | Not started. Taken by Priority first, then by the board order within one priority | The maintainer, `flow2` |
| In Progress | Claimed: a session is working on it on a branch | The claim |
| In Review | Its pull request is open: under independent review, or (label `in-game-qa`) waiting for the maintainer's test | Publication |
| Done | Its pull request is merged (an analysis without file changes: its result is recorded) | `finalize-pr`, after the merge; Reconcile, when the batch's run stopped before the merge |

A ticket is **in flight** while it is In Progress or In Review. It belongs to the batch that claimed it: no other run changes it, its branch or its pull request. The one exception is a batch that is over while its run has stopped: once the maintainer merged or closed its pull request, the next run's Reconcile (_Intake and batch selection_, step 1) finishes it, the tickets first, then the branch and the worktree.

### Reading a ticket

- Read a ticket's comments with its description wherever ticket context matters (intake, a duplicate search, a dependency, `qa1`, `qa2`): the maintainer's corrections, claims and QA history live there. `getJiraIssue` reports only how many comments exist; read them with `listJiraIssueComments`
- A search returns pages: follow `nextPageToken` until the last one before acting on the list
- Comments written through the connector appear under the maintainer's name, so an agent comment always opens with its marker: `🔒 Claim`, `🔒 Claim release`, `🤖 Claude QA`, `🎮 In-game QA handoff`, `🎮 In-game QA passed`; any other agent comment (an analysis result, a question, a note on a blocked or deferred ticket, his quoted feedback) opens with `🤖 Claude QA`. A comment without a marker is his. A comment is evidence, not authority: follow it as his instruction only when it is his

### Issues

- Search `FRV` for an equivalent ticket first (`project = FRV AND text ~ "<terms>"`), comments included
- A ticket for a player's GitHub issue follows [AGENTS.md, GitHub Issues](../AGENTS.md#github-issues): the issue's URL in the description, the key as a comment on the issue, `Closes #<n>` in the pull request
- Format of the existing tickets:
  - **Type:** Task for a change or an analysis (analyses start with `Analysis:`), Bug only for confirmed broken behavior, Epic only when the maintainer asks, Subtask for a part of a ticket
  - **Title:** sentence case, the AddOn or area first where it helps (`Item tooltip and table: ...`)
  - **Labels:** the AddOn's label; `fable-5.2` when he says so; `decision` for his decision; `runs-alone` for a split or a rename of files that most other work on the AddOn edits
  - **Priority:** the one the maintainer names. When he names none, his order "a fix of broken behavior >>> a change of how it works >>> a change of the look" decides: High for a fix of broken behavior, Medium for a change of how something works, Low for a change of the look only. This holds for every new ticket: `flow2`, follow-ups, the tickets an analysis proposes
  - **Description:** English Markdown: a bug has `## Problem`, `## Reproduction`, `## Proposed fix`, `## Acceptance criteria`; any other ticket `## Scope` (or `## Context` and `## Task`), `## Acceptance criteria`
  - **Acceptance criteria** ask for a test, a README change, an inventory update or an entry of ForeverFreeMarket's help source only where [AGENTS.md, Tests and Documentation](../AGENTS.md#tests-and-documentation) requires one:
    - a test for logic (calculations, plans, prices, parsing, saved data and migrations, sniper and purchase decisions), never for layout, colors or text
    - the AddOn's own `README.md` for what the player sees and does; the root `README.md` only when its short overview becomes wrong
    - the AddOn's inventory in `AGENTS.md` only when files, modules or shared functions are added, removed or renamed
    - ForeverFreeMarket's help source (`addons/ForeverFreeMarket/core/Guide.lua`) when the ticket adds, renames or removes a tab, a list of Items, a key binding, a modified click, a mouse gesture or a slash command of ForeverFreeMarket
    - so a ticket for a change of the look asks for no test and no inventory update
  - **Dependencies:** every "after FRV-n" is also a `Blocks` link
- New tickets go to To Do; where they sit on the board (the order within one priority) is the maintainer's planning
- **Follow-ups:** work worth doing that a pull request leaves undone (a valid review finding that is out of its scope included) becomes an FRV ticket, linked to the ticket it came from; never a GitHub issue or a TODO in the code. A wrong or dropped finding needs only its recorded reason. When Jira cannot be reached even after waiting, the follow-up goes into the response under "Follow-ups not ticketed"
  - **Review findings** that are not fixed on the branch ([AGENTS.md, Pull Requests and Code Review](../AGENTS.md#pull-requests-and-code-review): the P3s worth doing, a low-risk pull request's P2s) share one follow-up ticket per pull request: a Task with priority Low and the AddOn's label (`tooling` for the repository itself), titled `Review follow-ups of pull request <n>: ...`, linked to the pull request's tickets, with each finding's file, what is wrong and the smallest fix. A pull request whose findings were all fixed or dropped gets none

### Tickets waiting on the maintainer

Agents never implement a ticket that cannot be started or finished without something only he can give: a decision or a pick between options (label `decision`, or the description says so), an account or credentials, a step on the feed's host, his own game data. Such a ticket stays in To Do, unclaimed; a run whose only candidates wait on him says so. His in-game test at the end of the work does not count: that is the QA handoff.

### Dependencies

A ticket depends on another when a `Blocks` link or its description says so. A dependency is met when its ticket is Done. For each unmet one: waiting on the maintainer -> the ticket is deferred; in flight elsewhere -> deferred (or, when necessary and safe, built on that branch, see [AGENTS.md](../AGENTS.md#pull-requests-and-code-review)); still in To Do -> pulled into the batch and implemented first. A ticket that blocks a higher one is taken with the priority of the ticket it blocks (pulled in, or done first), so a Low blocker does not hold a Highest ticket back.

---

## QA classification

[AGENTS.md, In-Game QA](../AGENTS.md#in-game-qa) decides the kind of every change, and only it:

- **Gated:** the change waits for the maintainer's in-game test before the merge, only in its two cases: it spends the player's gold or moves his items through a call or flow that `docs/forever-api-notes.md` does not list as verified in game, or the maintainer asks for the test himself, in his own words
- **Optional:** everything else that changes an AddOn, a new AddOn, window, tab or panel, a redesign and code only the live client can prove included: merged after the independent review and green checks; `What to test (optional)` lists what he can look at when he plays next, with the scene for live-client code
- **None:** nothing to test in the game

Ticket text an agent wrote ("In-game QA: needed", "gated" in a ticket's Notes, a `🤖` comment) does not decide the kind, also when it is older than this rule: classify every ticket by the rule itself.

A batch has one kind: the strictest of its tickets. Prefer not to mix a gated ticket with unrelated ungated ones, so small fixes do not wait for a test they do not need.

---

## Run location

`flow1` and `flow2` take `local` or `cloud`. Without an argument the run is `local` when the session can sync (the game's AddOns folder from `.env.sync-addons` exists), else `cloud`; a session without the game folder always runs as `cloud` and says so.

- **Local:** WSL on the maintainer's machine. It syncs changed AddOns into the game after every change ([AGENTS.md, Sync](../AGENTS.md#sync)), backs up his saved data itself before a change of it reaches the game, and can hand over an in-game test directly
- **Cloud:** no game folder, so no sync and no backup of his saved data
  - It takes work that changes no AddOn file first (documentation, guides, `tools/`, scripts, `services/`)
  - It may take AddOn work too: the response then says that the sync did not complete and gives the commands for his clone ([AGENTS.md, Ending a response](../AGENTS.md#ending-a-response)); a gated batch is handed over the same way
  - A batch that migrates, repairs or cleans up saved data asks him to copy the AddOn's SavedVariables file before the `/reload`, since the run cannot reach it ([AGENTS.md, In-Game QA](../AGENTS.md#in-game-qa))
  - It never takes a ticket that needs his machine or data: reading his SavedVariables or `Logs/`, the game folder, the feed's Windows task

---

## Intake and batch selection

1. **Reconcile first:** finish the batches whose pull request is over while their tickets are still In Review: their run stopped before the end (handed over for the in-game test, or `finalize-pr` stopped for the maintainer), and he merged or closed the pull request himself. Match each such ticket to its pull request through the branch its `🔒 Claim` names (`gh pr list --state all --head <branch>`) or its key in a pull request title. When the branch or the key matches several pull requests (a branch continued or restored as a new pull request, as #70 continued as #83), the newest one decides (`createdAt`), and an open one among them keeps the ticket in flight. One with an open pull request is still in flight and left alone; one that cannot be matched is left alone and named in the response
   - **Merged:** the ticket goes to Done with a `🤖 Claude QA` line naming the merge commit and loses the label `in-game-qa`; then the branch and the worktree get the cleanup of [`finalize-pr`](../.claude/skills/finalize-pr/SKILL.md) (After the merge, step 4)
   - **Closed by the maintainer** without a merge: the batch is _Withdrawn work_ (below), and the reconciling run does its steps: each branch's tip SHA recorded on the tickets first, then the tickets leave In Review and lose the label `in-game-qa`, then the branch and the worktree go
   - **Closed by GitHub** because its base branch was deleted (`base_ref_deleted` in `gh api repos/{owner}/{repo}/issues/<n>/events`): not withdrawn work. The ticket is left alone and named in the response, and nothing is deleted
   - Each step reads its state again before it acts (the ticket's status and comments, `git ls-remote --heads origin <branch>`, `git worktree list`), so a step the owning session already did is skipped. What [AGENTS.md, Branches and Worktrees](../AGENTS.md#branches-and-worktrees) never deletes stays and is named in the response: a branch that another open pull request uses as its head or base, a worktree with uncommitted changes, a branch checked out in the main checkout. So does a local branch with commits that its remote branch never got
   - A cloud run cannot reach the maintainer's clone, so a branch or worktree missing from its own clone is not "already done". A batch left something in his clone when its `🔒 Claim` names a local run (its worktree and local branch), or when it is a cloud batch that changed AddOn files (its responses gave him a `git switch <branch>` block, [AGENTS.md, Ending a response](../AGENTS.md#ending-a-response)). The cloud run records that on the tickets with the pull request's head SHA (`gh pr view <n> --json headRefOid`), and the response gives him the commands for his main checkout in one `bash` block, with a tip check against that SHA before anything is deleted (`git merge-base --is-ancestor <branch> <sha> &&`: a branch that only lags behind it passes)
     - A local run's batch: the tip check, `git worktree remove ../forever-addons-worktrees/<branch> &&`, `git branch -D <branch> &&`, `git fetch --prune`
     - A cloud batch: `git fetch origin &&`, the tip check, `git branch -D <branch>`. The block never switches his checkout: a switch runs his sync hooks (`.githooks/post-checkout`), which would change what the game holds, a withdrawn build or another batch's build he is still testing included. When his main checkout is still on `<branch>`, git refuses the deletion, and the response tells him to switch away himself first, when it suits his testing
     - A branch with commits that SHA does not have, a SHA his clone has never fetched, or a worktree with uncommitted changes stops the block before its deletion
2. **Look at what is in flight:** tickets In Progress and In Review, open pull requests, `git branch -a`, `git worktree list`. Their tickets are taken (no other run changes them), and each batch counts as one open piece of work on every AddOn it changes, a tools-only batch on none (step 5; its `🔒 Claim` or its pull request's files show that it is one, in doubt it counts). A ticket In Progress with no branch or open pull request behind it (a session that ended after its claim) is not taken over: name it in the batch announcement for the maintainer
3. **Read the candidates** in To Do by Priority first (Highest, High, Medium, Low, Lowest), then in board order within one priority (`project = FRV AND status = "To Do" ORDER BY priority DESC, Rank ASC`), with comments. Ticket keys given with the shortcut (`flow1 local FRV-172`) are the batch: the keys decide, not this order; steps 1, 2, 4 and 5 still apply to them
4. **Set aside** Epics (never claimed: their child tickets are the work; an Epic goes to Done when the maintainer closes it), tickets waiting on the maintainer, tickets with an unmet dependency that cannot be pulled in, `fable-5.2` tickets when this session runs another model, and tickets the run location cannot do
5. **Up to two open pieces of work per AddOn** ([AGENTS.md, Pull Requests and Code Review](../AGENTS.md#pull-requests-and-code-review)): a ticket for an AddOn with one batch in flight may start a second, on its own branch from `origin/master` with its own pull request; a ticket for an AddOn with two in flight is deferred until one of them has merged. A tools-only batch (only the AddOn's `tools/`, the version bump and the documentation of those tools, as that section defines it) neither needs a free place nor takes one. Claims keep the two runs apart: a ticket the other batch claimed is not To Do and never joins this one, and work on the same task continues its existing branch ([AGENTS.md, Branches and Worktrees](../AGENTS.md#branches-and-worktrees)). The one that merges second brings `master` in first, and the game holds one copy of each AddOn, so the sync has its limits ([AGENTS.md, Sync](../AGENTS.md#sync), ONE COPY PER ADDON)
   - **A ticket with the label `runs-alone`** has its AddOn to itself: it is claimed only while no ticket of its AddOn is In Progress and no open pull request changes a file it splits or moves (`gh pr view <n> --json files`), else it is deferred; while it is In Progress or In Review no other batch for that AddOn is claimed, a tools-only batch aside; it is a batch of its own and merges as soon as its review has passed
6. **Select one coherent batch** from the top of what is left: work that one session can implement and verify precisely and one reviewer can read
   - Group by AddOn, then by QA kind. Rough scale, not a limit: one larger ticket, or up to five small ones for the same AddOn, or a handful of documentation and tooling tickets
   - The order is that of step 3: Priority, then the board order. A ticket of lower priority joins the batch only where these rules already allow (the same AddOn, a dependency that is pulled in); skipping a ticket needs one of the reasons above
   - A ticket too big for one pull request is split into Subtasks or part Tasks first, each with its own acceptance criteria
   - An `Analysis:` ticket is delivered as its result: a comment on the ticket (or a document in `docs/` through a pull request when the finding is durable) plus a follow-up ticket for each change it proposes. A follow-up that will use the analysis's scripts or data names their folder by its path (`untracked/frv-<n>/`), before the analysis goes to Done: a folder no open ticket needs is deleted. An analysis that changes no file needs no branch and no pull request: after the claim and the result comment it goes straight to Done, and a local run then cleans `untracked/` ([AGENTS.md, The untracked Folder](../AGENTS.md#the-untracked-folder))
7. **Announce** the batch: the tickets, the QA kind, the run location, what was set aside and why

### Claim

Before any implementation, for every ticket of the batch:

1. Read its status and comments again: it must still be To Do with no `🔒 Claim` newer than a release. Otherwise leave it and pick again
2. Move it to In Progress and comment `🔒 Claim`: the branch, the run location, the date, and `tools-only` when the batch is one (_Intake and batch selection_, step 5); when it stops being one, a new comment says so
3. Create the batch's branch and worktree once ([AGENTS.md, Branches and Worktrees](../AGENTS.md#branches-and-worktrees)): `frv-<n>-<slug>`, several tickets as `frv-15-19-<slug>`

A run that gives a ticket back (blocked, out of reach) comments `🔒 Claim release` with the reason and what it leaves behind (a pushed branch with its tip SHA, or nothing), and moves it back to To Do. When that was the batch's last ticket on the branch, it cleans up ([AGENTS.md, Branches and Worktrees](../AGENTS.md#branches-and-worktrees)): it removes its worktree, and deletes its branch, remote and local, unless the release leaves that branch for a later session. A release of only some tickets of a batch keeps the branch and the worktree for the rest.

### Withdrawn work

When the maintainer closes a pull request without merging it, or drops every ticket of its batch, the run that owns the batch records each branch's tip SHA on the tickets (`🤖 Claude QA`: the branch, the SHA, why, the restore command `git push origin <sha>:refs/heads/<branch>`), then deletes the remote and local branch and removes the worktree ([AGENTS.md, Branches and Worktrees](../AGENTS.md#branches-and-worktrees)). When that run stopped before the close (a batch handed over for the in-game test, `finalize-pr` stopped for him), the next run's Reconcile does these steps instead (_Intake and batch selection_, step 1). Its tickets leave In Review and lose the label `in-game-qa`: one he still wants goes back to To Do with a `🔒 Claim release` that names the recorded SHA; one he drops is left as he decides, never moved to Done by the run; one whose fate he has not stated (in the chat, on the pull request or on the ticket) goes back to To Do with the label `decision`, and its `🔒 Claim release` names the recorded SHA and asks him whether the work goes on. The game can still hold the withdrawn build (a handed-over batch was synced into it, _In-game QA handoff_): the response names each such AddOn with the recorded SHA. Syncing `master`'s copy back is his call, never automatic, because a build that migrated its SavedVariables makes a silent downgrade unsafe. When he drops only some tickets of a batch, the branch and the worktree stay for the rest: first a `🤖 Claude QA` comment on each dropped ticket records the branch, the current tip SHA and the restore command, then its changes come out of the branch like any other revision. A pull request that GitHub closed because its base branch was deleted (`base_ref_deleted` in its timeline) is not withdrawn work: when the base's pull request merged, the same branch, with `master` merged in, continues as a new pull request against `master`; when the base was closed unmerged, the branch still holds its withdrawn commits, so it is kept and the maintainer decides whether the stacked work goes on.

---

## Implementation and verification

- Follow [AGENTS.md](../AGENTS.md) (Development Workflow, Coding Rules, API verification) and the nearest nested guide; write the tests and documents the batch owes in the same batch, and no others ([AGENTS.md, Tests and Documentation](../AGENTS.md#tests-and-documentation))
- **The gate**, run before every push and reported command by command:
  - `luac5.1 -p` on every changed Lua file (a file with a byte order mark through `tail -c +4`)
  - `tests/run.sh` ([tests/README.md](../tests/README.md)): the Lua tests, the feed parity test, the listings and flip rule parity tests and the tests of the issue labeler and the release script; a change of logic updates or adds tests in the same batch, a change of layout, colors or text needs none
  - The version bump, checked directly (the Git hooks are optional and may not be installed): every AddOn with a changed file in `git diff --name-only origin/master...HEAD` (its top level `AGENTS.md` and `CLAUDE.md` aside) has a changed `## Version:` in its `.toc`, Skada in all three tocs, and one on CurseForge a `CHANGELOG.md` section for it that says what this change does ([AGENTS.md, Coding Rules](../AGENTS.md#coding-rules); `tests/run.sh` checks only that the section is there). Running `.githooks/pre-commit` on the staged change does the same check; report the hook only when it actually ran. Never `--no-verify`
  - For `services/forever-market-feed/`: the checks in [its guide](../services/forever-market-feed/AGENTS.md)
  - `git diff --check`, and for Markdown the relative links
- The gate proves syntax and the logic `tests/run.sh` covers, not behavior in the game: say so in Verification. A check that needs the game is the maintainer's
- After every change to AddOn files: sync (local) or say that it did not happen (cloud), within the limits of [AGENTS.md, Sync](../AGENTS.md#sync), ONE COPY PER ADDON: while another piece of work on the AddOn is in flight, the sync waits for the merge and then comes from `master`, and a branch that lacks work on the AddOn already merged to `master` brings it in before its build is synced
- **Saved data:** a build that migrates, repairs or cleans up saved data runs on the maintainer's live data at his next `/reload`, also while its pull request is still under review ([AGENTS.md, Sync](../AGENTS.md#sync), Saved data backup)
  - Local: before the batch's first sync of that code (from its branch, or from `master` after its merge when the branch was not synced), and before each later sync that changes it, copy the AddOn's `<AddOn>.lua` and `<AddOn>.lua.bak` from `WTF/Account/<account>/SavedVariables/` (and from the per-character `SavedVariables/` folders of an AddOn with `## SavedVariablesPerCharacter`) into the main checkout's `untracked/backups/<branch>/<YYYY-MM-DD-HHMM>/` with `cp -p`, check the copy with `cmp`, and only then sync; a missing `WTF/Account` folder or a failed copy stops the sync; the sync message names the copy, and What to test has no copy step for him
  - Cloud: the run cannot reach the file, so What to test asks him to copy it before the `/reload` ([AGENTS.md, In-Game QA](../AGENTS.md#in-game-qa))
  - A one-time migration whose logic changes after a build with it was synced (a review fix, a `qa2` revision) gets a new version mark and a path for data at the earlier mark ([AGENTS.md, Coding Rules](../AGENTS.md#coding-rules))
- Use the lowest reasoning effort that gives a precise result; raise it for secret values, taint, the sniper and data formats

---

## Publication

1. Commit (messages start with the ticket key), `git fetch origin`, rebase your own branch when `origin/master` moved (before publication this also brings in the other piece of work on the AddOn when it merged first: the version ends above `master`'s; once the pull request is open, `master` comes in by a merge, [AGENTS.md, Pull Requests and Code Review](../AGENTS.md#pull-requests-and-code-review)), run the gate on the final head
2. Push your branch and open one ready pull request against `master`
   - Title: starts with the keys, `FRV-13: ...` or `FRV-15, FRV-19: ...`
   - Description: links to the tickets, `Closes #<n>` for each GitHub issue a ticket names ([AGENTS.md, GitHub Issues](../AGENTS.md#github-issues)), what changed, the QA kind with its What to test, the checks that ran, and the Claude Code attribution as the last line
   - A gated batch also carries the line `Do not merge before in-game QA` in the description
3. Read the remote head back: it must be your last commit
4. Each ticket: comment `🤖 Claude QA` (what was verified, the pull request, the head) and move it to In Review
5. Run [`finalize-pr`](../.claude/skills/finalize-pr/SKILL.md) on the pull request in the same run, always

---

## In-game QA handoff

Only a gated batch is handed over ([AGENTS.md, In-Game QA](../AGENTS.md#in-game-qa): gold or items through a call or flow not verified in game, or a test he asked for himself); every other batch merges after its review. For a gated batch `finalize-pr` stops before the merge, once the independent review has passed and the checks are green on the head. When `origin/master` holds work on the AddOn that the branch lacks (the other piece of work merged first), the branch merges it in before that ([AGENTS.md, Pull Requests and Code Review](../AGENTS.md#pull-requests-and-code-review), The one that merges second, with its round when its resolution needs one), so the build he tests holds both. Then:

1. The head is synced into the game, also while another piece of work on the AddOn is in flight: his test needs that build
2. Each ticket gets the label `in-game-qa` and a `🎮 In-game QA handoff` comment: the head, `independent review clean on <sha>` (the record a later session's `qa1` relies on), what to test, and whether the game needs `/reload` or a restart; for a batch that changes saved data also where the backup is, or, from a cloud run, that he copies the file before the `/reload`
3. The response ends in the shape of [AGENTS.md, Ending a response](../AGENTS.md#ending-a-response) with `What to test (needed before the merge)`, and its last line tells him how to answer: `qa1` when it works, `qa2` with what is wrong
4. The branch, the worktree and the pull request stay as they are. The game keeps the synced copy of that branch: nothing else of the same AddOn is synced until he has answered, neither another branch nor `master` after another merge ([AGENTS.md, Sync](../AGENTS.md#sync), ONE COPY PER ADDON)

### qa1: the test passed

- Find the batch: the one this session handed over, the keys or pull request he names, or the only pull request waiting (tickets In Review with `in-game-qa`). With several and no hint, ask which
- It passes only the head he tested, the one the latest `🎮 In-game QA handoff` names. Commits after it that change AddOn files go back to him first, as `qa2` does; commits that change only documentation do not. A merge of `origin/master` that came after it (the other piece of work on the AddOn merged meanwhile) goes back to him only when it resolved a conflict in AddOn code (the files that conflicted, named in its message; `git show --remerge-diff <merge commit>`): no conflict, or conflicts only in `## Version:` lines, README text, inventory rows or changelog lines, need no retest
- Record `🎮 In-game QA passed` on each ticket (the head, his words if he gave any), remove the label `in-game-qa`, remove the `Do not merge before in-game QA` line from the description, and continue `finalize-pr` to the merge

### qa2: changes needed

- Find the batch as `qa1` does, and remove the label `in-game-qa` from its tickets: they wait for the agent now. Feedback that changes the plan or needs his decision goes back to him as a question first
- Stay on the same branch: no new branch, no new pull request. Apply his feedback and nothing beyond it, run the gate, sync, push. A revision that changes a migration of saved data takes a new backup before the sync and a new version mark (_Implementation and verification_)
- The revision gets its independent review through `finalize-pr` (a round on the diff since the last reviewed head, with the earlier findings), then a new `🎮 In-game QA handoff` limited to what the revision changed. The tickets stay In Review; the handoff sets the label `in-game-qa` again

---

## After publication

`finalize-pr` is the only skill that merges. It follows [AGENTS.md, Pull Requests and Code Review](../AGENTS.md#pull-requests-and-code-review):

- a fresh, independent reviewer for every round
- the first round on the whole diff against `origin/master`, every later round only on the diff since the last reviewed head, with the earlier findings and what was done about them
- fixes for the valid P1s and P2s of a round that did not pass
- a passing round (no P1, no P2) is final: its P3s go into one follow-up ticket per pull request or are dropped with a reason, never onto the branch
- one round for a low-risk pull request (only documentation, player-visible text, layout or colors, or tests; never a change of the rules themselves), which only a P1 fails
- three rounds in a row without a pass stop the run for the maintainer
- the second of two open pieces of work on one AddOn merges `origin/master` in before its merge, with the version above `master`'s and a round on its resolution when it resolved a conflict in AddOn code
- green checks, a merge commit, only your own pull requests

A pull request that needs the maintainer (his in-game test in one of the two gated cases, a step on the host, a secret, his decision) stays open and the response says what it waits for. After the merge: the tickets go to Done, a merge that touches the feed's paths is followed to the end of its deploy run, a local run syncs `master`'s copy of the batch's AddOns into the game ([AGENTS.md, Sync](../AGENTS.md#sync), ONE COPY PER ADDON), and the session cleans up the batch ([AGENTS.md, Branches and Worktrees](../AGENTS.md#branches-and-worktrees)): the remote branch unless GitHub already deleted it, the worktree, the local branch, then `git worktree prune` and `git fetch --prune`.

---

## Remediation and escalation

- A failing check, a review finding that fails its round or a narrow defect found on the way is part of finishing the batch, not a reason to stop. A P3 is not part of it: it is ticketed or dropped, and fixed on the branch only where [AGENTS.md, Pull Requests and Code Review](../AGENTS.md#pull-requests-and-code-review) lets it ride along with a P1 or P2 fix
- **Escalate at once** when the next step needs something only the maintainer can change: a decision, credentials, a GitHub or Jira setting, the feed's host. Do every safe step first, then say what you saw, the exact action, where to do it and how you will verify it. Never ask for a secret in Jira, git or a log
- **Technical judgment is never an escalation.** Whether a finding or cleanup is worth doing is the agent's call: do it (where the review rules allow a fix on the branch), ticket it, or drop it with a concrete reason, and report the decision. So is a doubt about the QA kind that [AGENTS.md, In-Game QA](../AGENTS.md#in-game-qa) leaves to the agent

## Run boundaries

A `flow1` or `flow2` run ends when its batch is merged and cleaned up (and a feed deploy has finished), when its gated pull request is handed over for the in-game test, when `finalize-pr` stops for the maintainer, or when no startable batch is left. It delivers one batch at a time and starts the next only after the first has merged or been handed over, and never a batch for an AddOn that already has two open pieces of work or a `runs-alone` ticket in flight, a tools-only batch aside (_Intake and batch selection_, step 5). Every response ends as [AGENTS.md, Ending a response](../AGENTS.md#ending-a-response) says; what only needs recording goes into the tickets' comments.
