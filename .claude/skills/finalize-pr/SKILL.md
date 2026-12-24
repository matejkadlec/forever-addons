---
name: finalize-pr
description: Carry one of your own pull requests in matejkadlec/forever-addons through its independent review to its merge - review rounds by a fresh pr-reviewer subagent, fixes, green checks, the merge, then the FRV tickets, the feed deploy check, the sync from master and the cleanup of the branch and worktree. Hands over instead of merging while the pull request waits for the maintainer (his in-game test, a step on the host, his decision). Use when the user types "finalize-pr 12", and right after publishing or updating any pull request.
---

# finalize-pr: independent review, then the merge

The rules are [`AGENTS.md`, Pull Requests and Code Review](../../../AGENTS.md#pull-requests-and-code-review); this skill is the procedure and may not weaken them. [`docs/ai-development-flow.md`](../../../docs/ai-development-flow.md) holds the handoff (_In-game QA handoff_) and the ticket rules. This is the only skill that merges.

## When it runs

- The maintainer says `finalize-pr <n>`.
- Right after a session publishes or updates a pull request as its own task work, in every case: no pull request is too small or too docs-only for it (a low-risk one gets its one round).

The run is not finished at a passed review or a green check. It ends only at one of the Stops below.

## Scope

- One pull request in `matejkadlec/forever-addons`. Before every write check `git remote get-url origin`.
- **Only your own pull requests are merged:** GitHub shows `matejkadlec` as the author, the head branch is in this repository (not a fork), and the Claude Code attribution ends the description. Anyone else's pull request is reviewed on request and reported, never fixed, pushed to or merged.
- It fixes verified findings on the branch as far as Review below allows (the P1s and P2s of a round that did not pass), pushes that branch, comments on the pull request, merges, follows the feed deploy run, keeps the tickets in step and closes the GitHub issues they name (`AGENTS.md`, GitHub Issues). It never deploys by hand, re-runs the deploy workflow, touches the feed's host, weakens a check, or uses `--no-verify`, `--admin` or auto-merge.
- Never mention a bot account (`@...`) on the pull request: GitHub treats a mention as a request to it.
- Never read or print `.env` files, tokens or the feed server's private configuration, and never put them into a review bundle, a comment or a report. The one exception is `.env.sync-addons`, which holds only the game path: the sync and the saved data backup source it (`AGENTS.md`, Sync).

## Start

1. **Resolve the target:** `gh pr view <n> --json number,title,url,state,isDraft,isCrossRepository,author,headRefName,headRefOid,baseRefName,body`. Closed or merged: go to Stops. Not your own: review only. A pull request whose base is another branch (work stacked on an open pull request) is reviewed against that base and merged only after the base has merged and it was retargeted to `master`.
2. **Locate the worktree:** `git fetch origin`, then reuse the worktree `git worktree list` shows for the head branch or create one (`AGENTS.md`, Branches and Worktrees). Uncommitted changes or local commits that are not yours: change nothing and ask.
3. **Note the holds** from the description and the changed files (`gh pr diff <n> --name-only`):
   - **In-game QA:** the description says `Do not merge before in-game QA`. When it does not, add the line yourself only when the change is one of the two gated cases of `AGENTS.md`, In-Game QA (it spends gold or moves items through a call or flow that `docs/forever-api-notes.md` does not list as verified in game, or the maintainer asked for the test in his own words), no `In-game QA passed on <sha>` is recorded and he has not said that he does not want to test it. A new AddOn, window, tab, redesign or code only the live client can prove is no such case, and ticket text an agent wrote does not make it one;
   - **Maintainer:** a step on the host, a new secret or config file, his decision, any other "do not merge before ..." note;
   - **Feed deploy:** the diff touches `services/forever-market-feed/**` or `.github/workflows/market-feed.yml`, so the merge deploys the server and the pull request's `Checks` run must appear and pass first.
4. **Jira:** when the tools are missing, check again every minute (`AGENTS.md`, Issue Tracking). The review does not wait for Jira; the ticket steps do.

## Review

`AGENTS.md`, Pull Requests and Code Review decides: a passing round is final, only the first round reads the whole diff, a low-risk pull request gets one round, three rounds in a row without a pass stop the run.

### Low-risk or not

Before the first round, decide from the changed files and the diff whether the pull request is **low-risk**: every change in it is Markdown or other documentation, player-visible text, the layout or colors of an AddOn, or tests (the version bump such a change needs counts with it). A change of the rules themselves is never low-risk: the root `AGENTS.md` and `CLAUDE.md`, `docs/ai-development-flow.md` and everything in `.claude/`; the nested guides and all other documents stay low-risk. In doubt it is not. The kind goes into the bundle's metadata and into each round's comment, and it holds for the later rounds too, unless a later commit brings in another kind of change.

The reviewer is told the kind and says so in a line after the verdict when the diff holds another kind of change. That line is a doubt, and it decides: from that round on the pull request is not low-risk, so that round's P2s fail it like any other pull request's.

### Which round runs

Read the rounds recorded in the pull request's comments first. The **last reviewed head** is the head of the latest recorded round, or the head a later comment carried the review to (the last two rows).

| State of the pull request | What runs |
| --- | --- |
| No round recorded | The first round, on the whole diff `git diff origin/<base>...HEAD` (three dots, after a fetch) |
| The last round did not pass and its fixes are pushed | A round on `git diff <last reviewed head>..HEAD`; a range that holds a merge of `origin/<base>` is split at it (below the table) |
| The review passed and the head is the last reviewed head | No round: go on to Checks |
| The review passed and commits came after it (a `qa2` revision, a fix for a failing check, any other work) | A round on `git diff <last reviewed head>..HEAD`; a range that holds a merge of `origin/<base>` is split at it (below the table) |
| The head moved by a rebase onto `origin/<base>` | Read `git range-diff origin/<base> <last reviewed head> HEAD`. The rebase stopped for no conflict and every commit is marked `=`: no round, only green checks. Otherwise a round on the conflicting parts: that output and the files that conflicted |
| The head moved by a merge of `origin/<base>` into the branch (the second of two open pull requests of one AddOn, _Merge_ below; a shared branch) | Read the merge's resolution: the files that conflicted (the merge commit's message) and `git show --remerge-diff <merge commit>` (git 2.36 or newer; older: `git diff <merge>^1 <merge>` and `git diff <merge>^2 <merge>` on those files). Plain `git show` hides a conflict resolved by taking one side. No conflict, or conflicts only in `## Version:` lines, README text, inventory rows or changelog lines: no round, only green checks. A conflict resolved anywhere else, in AddOn code above all: a round on that resolution and the files that conflicted, like a revision |
| A low-risk pull request got a one-line fix for a P2 | No round, only green checks |

- **A range that holds a merge of `origin/<base>`** (the merge and a round's fixes in one push, a `qa2` revision that brought `master` in, commits after a passed review): `git diff <last reviewed head>..HEAD` would show what the merge brought from `master` as the branch's own change and hide how its conflicts were resolved. The round reads instead the branch's own commits, split at each such merge (`git diff <last reviewed head>..<merge>^1` and `git diff <merge>..HEAD`; the first parent is the branch), and beside them each merge's resolution as the merge row says (the files that conflicted, `git show --remerge-diff <merge>`). A merge with no conflict, or with conflicts only in `## Version:` lines, README text, inventory rows or changelog lines, adds only its list of conflicted files. With no commit of the branch's own in the range, the merge row alone decides
- Where a moved head needs no round, a pull request comment carries the review to it: `No new round for <new sha>: <the reason>` (a clean rebase of `<reviewed sha>` with every commit unchanged, a merge of `origin/master` with no conflict or conflicts only in the version line or documentation lines, or the one-line fix and its finding). That head is the last reviewed head from then on
- A pull request that was open before these rules (FRV-256) enters the table with the rounds it has recorded: they count as reviewed

### A round

1. **Build the review bundle** in the session's scratchpad directory, never inside the repository:
   - the round's diff, as the table says;
   - for every round after the first, the earlier findings with what was done about each (from the rounds' pull request comments);
   - a short metadata file: the pull request's title, the tickets' descriptions and comments (the maintainer's request, his `qa2` feedback included), the round's number and what its diff is (the whole diff, the diff since `<sha>`, a rebase's range-diff, a merge's resolution: `git show --remerge-diff` with the files that conflicted, or a range split at a merge: the branch's own commits and the merge's resolution), whether the pull request is low-risk, the head SHA, the worktree path and the path of a wow-ui-source `forever` clone (`untracked/wow-ui-source` in the main checkout; clone it when it is missing).
2. **Start a fresh reviewer:** the Agent tool with `subagent_type: pr-reviewer`, one new agent per round, never a continued one and never a fork. Give it the bundle paths and the worktree root, and nothing of your own reasoning about why the change is right.
   - A session that started before `.claude/agents/pr-reviewer.md` existed cannot start that type. Then use a fresh general-purpose agent, give it `.claude/agents/pr-reviewer.md` to read as its instructions and tell it that it is read-only.
3. **Verify every finding** against the code yourself before acting on it:
   - valid P1: fix on the branch, one commit per root cause;
   - valid P2: the same. In a low-risk pull request only when the fix is a one-liner; any other P2 there goes to the follow-up ticket;
   - valid P3: never a commit of its own. In a round that did not pass, a small one inside the pull request's scope may ride along in the commits that fix that round's P1s and P2s. Every other one goes to the follow-up ticket when it is worth doing, or is dropped with a one-line reason;
   - the reviewer's in-game QA finding (a change of one of the two gated cases that is not marked `Do not merge before in-game QA`; a P2): it fails a low-risk round too, so the gate is not lowered. A valid one is met by adding the line to the description: no commit and no new round, and a round with no other finding that fails it passes once the line is there;
   - wrong, or against the maintainer's request, or needing his decision: do not apply it. Note it in a pull request comment with your reason.
     - A finding that fails its round (a P1 or P2; in a low-risk pull request only a P1 and the in-game QA finding): the round has then not passed and the pull request stays open until the maintainer answers: stop under User needed (`AGENTS.md`: you never overrule the reviewer alone). When he confirms the rejection, record his answer in that pull request comment: it stands for every later head of this pull request, goes to every later reviewer as "rejected, confirmed by the maintainer on <date>", and a re-report of it does not fail a round, unless the code it concerns changed since; then it is verified as a new finding. When he sides with the reviewer, fix it and run the next round.
     - Any other finding (a P3, any other P2 of a low-risk pull request): it needs its recorded reason in the round's comment and a line in the response. One that needs his decision is asked in the response and goes into the follow-up ticket as a question; it never holds the merge.
4. **A round passes** when it has no P1 and no P2 (a low-risk pull request: no P1 and no in-game QA finding); a rejected finding of that kind that the maintainer has not confirmed counts against it. **A passing round is final:** it ends the review of the pull request. Nothing is committed for its P3s, so the head stays the reviewed one; the one commit that may follow is a low-risk pull request's one-line P2 fix.
5. **After a round that did not pass:** fix (step 3), run the gate (flow document, _Implementation and verification_), bump versions where AddOn files changed, sync the changed AddOns into the game (within `AGENTS.md`, Sync, ONE COPY PER ADDON), push once and read the remote head back. A low-risk pull request's one-line P2 fix takes the same steps. A sync of a build that migrates, repairs or cleans up saved data takes the backup of his saved data first whenever the batch has no backup of that code yet (the batch's first sync of it, also when an earlier cloud run could not sync) or the fix changed it; a fix that changes a migration an earlier build of this pull request brought into the game also gets a new version mark (_Saved data_ in that section).
6. **Follow-up ticket:** when the review ends (a pass, or a stop for the maintainer), every finding that goes to the follow-up ticket goes into one ticket for the whole pull request (flow document, _Issues_, Follow-ups: Low, the AddOn's label, linked to the pull request's tickets). No such finding, no ticket.
7. **Record the round** when its findings are dealt with, pass or not, and before the next round starts: a pull request comment with the round's number, the head, what the round read (the whole diff, the diff since `<sha>`, a rebase), whether the pull request is low-risk, the verdict, and every finding with what was done about it (fixed in `<sha>`, to the follow-up ticket, dropped or rejected with the reason, waiting for his decision). The comment of the review's last round names the follow-up ticket's key (`FRV-<n>`); a round before it only says which findings go there. A later session reads these comments to find the last reviewed head and to give the next reviewer the earlier findings.
8. **The next round** follows a round that did not pass, on the diff since the last reviewed head (_Which round runs_). After three rounds in a row without a pass there is none: stop under User needed with the open findings.
9. **Record the pass:** the passing round's comment says `Independent review clean on <sha>` and names the rounds the pass rests on (round 1 on `<sha>`: the whole diff against `origin/master`; each later round: the diff since). It is written only when no finding that fails a round is still waiting for his decision: such a finding is an open maintainer hold, and the pull request is neither handed over as clean nor merged before he has answered it. In a later session that record counts as the pass; a new round runs only where the table above asks for one.

## Checks

Read `gh api repos/matejkadlec/forever-addons/commits/<head sha>/check-runs`. Every pull request waits for its `Tests` run (`.github/workflows/tests.yml`) to appear and pass; with a feed deploy hold the `Checks` run is waited for too. Any other check not reported counts as green. Pending runs are waited for. A failing run is read (`gh run view <id> --log-failed`) and fixed on the branch like a P1; it is never re-run to get a different answer and never worked around.

## Handoff instead of a merge

With an in-game QA hold, do not merge. The hold is closed by a recorded pass (`🎮 In-game QA passed` on the tickets, `In-game QA passed on <sha>` in the description) for the current head, or for an earlier head when no AddOn file changed since (`git diff --name-only <sha>..HEAD -- addons backports`, the top level guide files aside) other than by merges of `origin/master` that resolved no conflict in AddOn code (_Which round runs_, the merge row; flow document, _qa1: the test passed_); [`qa1`](../qa1/SKILL.md) records it. While the hold is open: when `origin/master` holds work on the AddOn that the branch lacks, merge it in first as _Merge_ below says (with its round when _Which round runs_ asks for one), so the build he tests holds both; once the review has passed and the checks are green, sync the head's AddOns into the game, also while another piece of work on the AddOn is in flight (with the backup of his saved data first under the same rule as step 5), set the label `in-game-qa` and a `🎮 In-game QA handoff` comment on each ticket (the head, `independent review clean on <sha>`, what to test, `/reload` or restart, for a batch that changes saved data where the backup is or, from a cloud run, that he copies the file first; after a `qa2` limited to what the revision changed), and end the response with `What to test (needed before the merge)` (flow document, _In-game QA handoff_). The run continues when he answers `qa1` or `qa2`.

## Merge

All of these hold: the review has passed and the head is its last reviewed head (_Which round runs_); the checks are green on that head; no hold is open; the branch holds what `origin/master` has of its AddOns (below); the branch has no other conflict with `master` (your own branch: rebase onto `origin/master` and push with `--force-with-lease`; a shared branch: merge `origin/master` in; _Which round runs_ then says whether the new head needs a round).

**The second of two open pieces of work on one AddOn** (`AGENTS.md`, Pull Requests and Code Review, The one that merges second): after `git fetch origin`, when `git diff --name-only HEAD...origin/master -- <the AddOn folders the branch changes>` lists a file (the other pull request merged first, also while this one was in review), merge `origin/master` into the branch (a merge, not a rebase), keep both changes in every conflict, and set `## Version:` above `master`'s (a conflict in the version line, or the merge leaving it equal to `master`'s: take `master`'s and bump it as the branch's own change asks; Skada in all three tocs) and, in the `CHANGELOG.md` of an AddOn on CurseForge, its own section on top under that version, all in the merge commit, whose message names the files that conflicted (`Conflicts:` and the list of `git diff --name-only --diff-filter=U`, taken right after `git merge` stops, before any `git add`). Then the gate (`luac5.1 -p` on the changed Lua files, `tests/run.sh`, the version checked directly: the pre-commit hook skips merge commits), push, read the remote head back, and let _Which round runs_ decide by the merge's resolution whether it needs a round. Its sync follows `AGENTS.md`, Sync, ONE COPY PER ADDON.

`gh pr merge <n> --merge --match-head-commit <sha>`: a merge commit, the way the maintainer merges. Then confirm `state: MERGED` and note the merge commit.

## After the merge

1. **Tickets:** each one gets a `🤖 Claude QA` line with the merge commit and moves to Done; the label `in-game-qa` is gone. A GitHub issue a ticket names is closed by the merge (`Closes #<n>`); one still open is closed with a `🤖` comment naming the merge (`AGENTS.md`, GitHub Issues).
2. **Feed deploy:** when the merge touched the feed's paths, find the `Market feed` run for the merge commit (`gh run list --workflow market-feed.yml --branch master`), follow it to its end and report the result. A failed run is reported to the maintainer at once with the failing step; nothing is re-run and the host is not touched.
3. **Sync from `master`:** a local run syncs `master`'s copy of the AddOns the batch changed right after the merge (`AGENTS.md`, Sync, ONE COPY PER ADDON), also when it synced the branch before: in the batch's worktree, `git fetch origin && git switch --detach origin/master`, then `ENV_FILE=<main checkout>/.env.sync-addons scripts/sync-addons.sh <AddOn> [...]`. A build that brings a migration, repair or cleanup of saved data that no earlier sync of this batch brought gets the backup of his saved data first (`AGENTS.md`, Sync, Saved data backup). Not while another pull request of that AddOn waits for his in-game test (label `in-game-qa`): its build stays in the game, and its own merge syncs `master`. A tools-only batch syncs nothing, and a cloud run of one gives him no block, while another piece of work on the AddOn is in flight (the same section). Any other cloud run gives him the block with `master` instead (`AGENTS.md`, Ending a response). A batch that changed no AddOn file has nothing to sync
4. **Cleanup, always** (`AGENTS.md`, Branches and Worktrees: your own branch, the batch you merged, or a stopped batch that Reconcile finishes), in this order:
   1. Remote branch: `git ls-remote --exit-code --heads origin <branch>`; GitHub deletes head branches on merge, so it is usually gone already; when it is still there and no other open pull request uses it as its base or head (`gh pr list --state open --base <branch>` and `--head <branch>`; a deleted base closes a stacked pull request), `git push origin --delete <branch>`
   2. Worktree: `git worktree remove <path>` when it holds no uncommitted changes (never `--force`); with changes you did not make, leave it and tell the maintainer
   3. Local branch: `git fetch origin`; when `git merge-base --is-ancestor <branch> origin/master` confirms the merge, or (a squash or rebase merge by someone else) `gh pr view <n> --json state,headRefOid` reads `MERGED` with `headRefOid` equal to the local tip, `git branch -D <branch>` (`-d` can refuse because the main checkout's `master` lags behind)
   4. `git worktree prune` and `git fetch --prune`; report what was removed in Verification

## Stops

- **Merged**, synced from `master` (local) and cleaned up (and a feed deploy finished): report and stop.
- **Handed over** for the in-game test: report in the What to test shape and stop until `qa1` or `qa2`.
- **User needed:** a maintainer hold, a rejected finding that fails its round, such a finding that needs his decision, three rounds in a row without a pass, a failing check that needs something only he can change, a failed deploy. Say exactly what he has to do and where; the pull request stays open.
- **Not your own pull request:** report the review, change nothing.
- **Closed unmerged, or merged by someone else:** report; after a foreign merge still do After the merge. Your own pull request that the maintainer closed without a merge is withdrawn work (flow document, _Withdrawn work_): record the branch's tip SHA on each ticket first, then the Cleanup steps above with the merge check of step 3 left out. One that GitHub closed because its base branch was deleted (`gh api repos/matejkadlec/forever-addons/issues/<n>/events` shows `base_ref_deleted`) is not withdrawn. When the base's pull request merged (`gh pr list --state merged --head <base>`): merge `origin/master` into the branch, open a new pull request from it against `master` that names the closed one, and run this skill on the new one. When the base was closed unmerged: keep the branch and stop under User needed, since it still holds the base's withdrawn commits.

## Report

Every response ends as [`AGENTS.md`, Ending a response](../../../AGENTS.md#ending-a-response) says. Verification names each review round with what it read, its verdict and what happened to every finding (fixed in `<sha>`, ticketed as `FRV-<n>`, dropped or rejected with the reason), a head that needed no round and why, the gate's commands, the check runs on the head, the merge commit and the deploy run. Never "all checks passed" for a partial run.
