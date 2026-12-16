---
name: implement-spec
description: "Implement the result of /erp-sf:to-spec and /erp-sf:to-tickets in code."
disable-model-invocation: true
---

You have been provided a spec. This spec should have tickets associated with it, describing how to implement the spec.

The issue tracker is described in [`issue-tracker.md`](../../reference/issue-tracker.md) in this plugin (local markdown under `.scratch/`).

The goal is the entire spec implemented on a single **integration branch**, with every ticket resolved the way the issue tracker closes work.

The tickets are not a list of steps. They are a **task graph** with blocking relationships between them. This means there is always a **frontier** of tickets which are ready to be grabbed.

Communication to and from subagents should be sparse. Communicate primarily through **context pointers**: to the spec, tickets, research notes, and previous commits. Don't duplicate information already available via pointers.

**Implementer subagents** should be run in the background where possible for maximum concurrency.

## Steps

1. Read the spec and tickets to understand the task graph. **Then get one approval for the git work**, before any of it: name the integration branch and its base (`origin/develop`), say that each ticket gets a worktree and a branch with commits that are merged into the integration branch, and ask whether to open a draft PR (which pushes the branch). Put the ticket key in every branch name (`LT-123456-…`): the repo's commit hook needs it. Without a yes, stop here and offer `/erp-sf:implement`, which leaves changes uncommitted.

2. (optional) Use an **exploration subagent** to conduct any exploration required by the tickets - relevant codebase files or external documentation. Ensure the exploration subagent can save files - it should save its markdown notes in a directory outside the repo, accessible by all future subagents. This lets **implementer subagents** focus on implementation rather than exploration.

3. **Write the placement rows** for Salesforce work: for each file the tickets add or change, its package and why, following [`package-placement.md`](../../reference/package-placement.md). `sf-feature-builder` stops at a file that has no row. Save the table next to the spec, show it to the user, and settle open questions before building.

4. Create the integration branch. Only if the user approved a PR in step 1, open a draft after the first merge in step 6 (a branch with no commits ahead of develop can't open one). The erp-sf guard still asks before each commit and push.

5. Use **implementer subagents** to implement each ticket. Use `erp-sf:sf-feature-builder` for Salesforce metadata, Apex and LWC, and a general subagent for anything else. **You do all the git work; implementers never commit, merge or reset.** For each ticket:
   - create the worktree and the ticket's branch from the integration branch's current tip;
   - start the implementer with absolute paths to its worktree, the spec, its ticket and the placement table, its own placement rows, and the test seam. `.scratch/` is untracked, so a worktree doesn't have it: the paths must point to the main checkout;
   - tell it to work only in that worktree and to build with `erp-sf:tdd`.

6. Once an **implementer subagent** completes, read its report and diff, commit its work on the ticket's branch, and merge the integration branch's tip into it. If that merge conflicts, use a **merger subagent** to resolve the files, then commit. Rerun the ticket's tests after a merge that brought in changes, then merge the ticket's branch into the integration branch.

7. If this changes the **frontier** of available tickets, kick off more **implementer subagents** to work on the new tickets. This allows for maximum concurrency.

8. Once all tickets are complete, call the Skill tool with `code-review` on the integration branch. Fix all issues raised by the code review in a single **implementer subagent**, and commit the fixes yourself.

9. Set each finished ticket to `Status: done`, and report the integration branch. If a draft PR exists, ask before marking it ready for review.

10. Clean up the worktrees you created.
