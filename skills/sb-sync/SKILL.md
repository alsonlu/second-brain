---
name: sb-sync
description: Refresh the second-brain store and surface drift — re-runs each project's claim patterns over a window bounded by that project's own as-of stamp, flags whatever no longer verifies instead of correcting it, names which sources were searched and which could not be reached, and commits only when something actually changed. Use when the captain asks to sync, refresh or check the second brain, or when the loader reports a stale root context.
user-invocable: true
---

# sb-sync

Refresh the store and surface drift.

**This is the first skill that writes the store on the strength of external
evidence, which makes it the first that can silently damage it**
(`docs/design.md` §7). It is built after `sb-report` for exactly that reason:
`sb-report` is a pure read, so it is where the claim patterns get proved before
anything starts writing on the strength of them.

Read that sentence as an instruction about tone. Every other skill in this set
can be a bit eager. This one cannot.

## What it is not

- **Not a corrector.** It flags. It does not fix, rewrite or delete anything in
  the store. There is no mode that does, and that is deliberate: this is the one
  skill with no human reading each item, so a wrong "fix" here is invisible and
  permanent (§8.6).
- **Not an archiver.** It never changes a project's `status:` and never demotes
  `src:`. A project it cannot find is a project it cannot find — `src: captain`
  stands on the captain's word alone and is never demoted for lack of evidence
  (§10 D3). The accepted consequence is that staleness in those projects is only
  ever caught by them.
- **Never a hook.** Do not wire this into `SessionStart`, ever. The loader is
  local-only by decision and a source-system call behind a hook is the
  rate-limit incident in §8.5 multiplied by every session the captain starts.

## Do this

### 1. Plan, stalest first

```bash
scripts/sb-sync-plan.sh --cap 4
```

The plan gives one block per project, ordered stalest-first, each with the
window its own `as-of:` age implies and the queries that window justifies. Use
it rather than composing your own: the query shapes come from
`../sb-report/scripts/sb-report-plan.sh`, called once per project, so a sync and
a report ask the *same* question of the same project and "found nothing" means
the same thing in both.

**Path-scoped repos.** If a project's `repos:` has `owner/repo:path/` entries, the
plan also gives `pr_path_filter=<repo>: <paths>` and a `pr_path_filter_note`.
`pr_search=` is repo-wide there, so for each PR it returns from that repo, fetch
its changed files (`gh pr view <n> --json files`) and drop the PR unless a
file is at or under a listed path. Do this before counting, resolving keys or
reporting anything — an unfiltered monorepo PR list is the noise this exists to
remove. Say in the output that results were path-filtered.

Three things in the plan change what you do:

- `skip=true` — stamped today. There is no interval to re-search. Skip it; do
  not widen the window to find something to do.
- `window_basis=ceiling` — the stamp is missing, unparseable or in the future,
  so the window could not be derived from staleness and this project costs a
  full-ceiling sweep. Say so, and suggest restamping the header.
- `run.dropped` — projects the cap excluded. **They were not searched.** Name
  them in whatever you report; a run that quietly covered half the portfolio
  reads as a clean sweep, which is §8.8 exactly.

### 2. Check your own reach before you search

Authorization is per-client, not per-environment (§8.8). Probe your tool surface
first and keep the list of what you could not reach — you will need it, and it
is load-bearing rather than decorative here: it blocks the restamp in step 4.

An absent tool means *"I cannot see it from here,"* never *"it does not exist."*
Never report the captain's work as absent because you could not reach the system
holding it. The surfaces and the capabilities to look for are in
[`../sb-report/references/sources.md`](../sb-report/references/sources.md).

### 3. Read, and compare against the header rather than against your memory

For each planned project, run its queries and compare the result with what
`projects/<slug>/CLAUDE.md` claims. What you are looking for is in
[`references/drift.md`](references/drift.md) — the five kinds of drift worth a
line, and the three kinds that are noise.

The one to be slowest about: **a project with no trace in any source is not a
dead project.** It is far more often a project whose claim patterns are too
narrow, or whose work lives on a surface you could not reach. Check the patterns
before you doubt the project.

### 4. Record it

```bash
scripts/sb-sync-apply.sh --project catalog-migration \
  --searched "jira,github,slack" --unreachable "confluence" \
  --src "CAT-4134" --found "epic moved to In Review on 2026-09-28" \
  --drift "header says the storefront cutover is pending; PR #4120 merged it on 2026-09-22"
```

`--searched` is required and has no default. A finding that does not say where
you looked cannot be weighed later, and absence of findings across an unnamed
set of sources means nothing at all.

The script refuses rather than damages. It will not write if:

- `--no-trace` is given with nothing searched — that is not a finding, it is a
  run that did not happen, and it is the shape of the failure that would
  eventually get a live project archived;
- `--restamp` is given after a partial sweep. **Restamping marks a project
  verified as of that date, so doing it having not reached Slack is the
  undeclared partial sweep that §8.8 names as the failure.** The old stamp
  survives on purpose, so the next run still knows the project is stale;
- the root context is over its 60-line budget. Trim or archive, then re-run. Do
  not raise the budget — every session pays for that file (§10 D1).

Use `--dry-run` first on anything you are unsure of. A refusal is information:
relay it with its reason.

### 5. Restamp only what you actually verified

`--restamp <today>` on a project whose sweep was complete. Nothing else. A
restamp is a claim that someone looked at every surface the project's patterns
name, and it is what makes the *next* run cheap — so an undeserved one makes
every future run cheap and wrong.

### 6. Commit only if something changed

`--commit` does nothing when nothing changed, and says so. A commit per run
regardless of findings makes `git log` useless for the one question local git is
here to answer: when did this become wrong (§8.1).

### 7. Report drift to the captain, in their terms

Drift is the output. Lead with it:

- what changed, per project, with the evidence and its date;
- what could not be reached, and therefore what this run cannot claim;
- which projects were dropped by the cap;
- any project whose claim patterns look like the real problem — a project with
  no trace anywhere is evidence about its `keywords:`, `jira:` or `slack:` line
  at least as often as it is evidence about the project.

## Helpers

| Script | Does |
|---|---|
| `scripts/sb-sync-plan.sh` | the staleness-bounded plan, stalest first. Writes nothing. |
| `scripts/sb-sync-apply.sh` | the only writer. Flags, restamps on a complete sweep only, enforces the budget, commits only on change. |
| `../../scripts/sb-window.sh` | `span`, which measures the staleness. One copy of the date arithmetic. |
| `../sb-report/scripts/sb-report-plan.sh` | the query shapes. Called, never reimplemented. |
| `../sb-capture/scripts/sb-append.sh` | every store write goes through it, so this skill has no way to rewrite a line. |
