---
name: sb-report
description: Report what happened over a period, by project, from the second-brain workspace — runs each project's claim patterns over a bounded window, resolves the Jira keys in PR titles and branch names so the report says what the work was, and picks up decisions that only ever happened in Slack. Reads only; writes nothing anywhere. Use when the captain asks what they did last week, wants a status summary, or is writing an update.
user-invocable: true
---

# sb-report

What happened over a period, by project.

**This skill writes nothing, anywhere.** Not the store, not a file, not a Jira
comment. That is the point: it is a pure read, it cannot corrupt the store, and
it is therefore the safe way to find out whether the claim patterns actually
work before `sb-sync` starts writing on the strength of them
(`docs/design.md` §7).

If the captain wants the output kept, they say so and you capture the specific
facts worth keeping with `sb-capture`. A report is not a store write.

## Do this

### 1. Plan the window and the queries

```bash
scripts/sb-report-plan.sh --window 2w
```

The plan prints, per project, the exact query for each surface its claim
patterns justify — plus `stale=`, and the surfaces the project has no claim
pattern for at all. Use it rather than composing your own queries: two reports
built from differently-worded searches are not comparable, and "nothing
happened" then becomes indistinguishable from "I asked a different question."

**Path-scoped repos.** If a project's `repos:` has `owner/repo:path/` entries, the
plan also gives `pr_path_filter=<repo>: <paths>` and a `pr_path_filter_note`.
`pr_search=` is repo-wide there, so for each PR it returns from that repo, fetch
its changed files (`gh pr view <n> --json files`) and drop the PR unless a
file is at or under a listed path. Do this before counting, resolving keys or
reporting anything — an unfiltered monorepo PR list is the noise this exists to
remove. Say in the output that results were path-filtered.

The window is bounded and clamps at 90 days, loudly. If it clamped, say so in
the report — a narrower window than they asked for changes what the report can
claim.

### 2. Check your own reach before you run anything

Authorization is per-client, not per-environment (§8.8). Probe your tool surface
and note what is missing. **An absent tool means "I cannot see it from here,"
never "it does not exist."** The report must name the sources it read *and* the
sources it could not reach — a thin report that looks complete is the failure
mode, not a thin report that says it is thin.

The capabilities to look for are in
[`references/sources.md`](references/sources.md). Tool names differ between
installations (§4), so never copy them from another skill.

### 3. Run each surface once, within the plan's bounds

One pass per source per invocation. Per-source caps. Never a corpus sweep —
these are org-wide gateways serving other engineers (§8.5).

### 4. Turn PRs into work, not into noise

A list of PR titles is not a report. Extract the Jira keys from every PR title
and branch name and resolve them, so the report says what the work *was*:

```bash
../../scripts/sb-keys.sh extract --lax "$pr_title $branch_name"
```

Then `getJiraIssue` each distinct key, once. Use `--lax` for branch names, which
carry lowercase keys as often as upper.

Two things to be honest about:

- **A key that does not resolve stays visible as unresolved.** Extraction is
  pattern-only by design — `UTF-8` matches the shape of a key. Say "3 PRs, one
  key I could not resolve (`XYZ-1`)" rather than dropping it.
- **A PR with no key is still work.** Report it under its repo, and note that it
  carried no key — that is the share tier 1 cannot see (§6), and it is worth the
  captain knowing which of their work is invisible to routing.

### 5. Pick up what only ever happened in Slack

Decisions frequently exist nowhere else. **Run whichever question the plan gives
you, and only that one.** `slack_scope` says which:

- `slack_scope=channel` — one `slack_query=in:#<channel>` line per channel the
  project declared. This is the precise question: what happened in this
  project's own room. Run each query separately; the plan emits one per channel
  because `in:` is not confirmed to compose here, and a query that silently
  scopes to the first channel reads as nothing happening in the others.
- `slack_scope=terms` — the project declared no channel, so the plan falls back
  to the `slack_terms` list and emits a `slack_precision` line saying so. This
  is a lexical sweep of the whole workspace, not a scoped question. Report it as
  the weaker signal it is, and if the project does have a channel, say that
  putting it in `slack:` would make the next report precise.

Never run both. A channel scope and a term list answer different questions, and
mixing their results into one set leaves no way to say which produced what.

Either way, filter to the window yourself — the plan does not fold the date
bound into the query, because Slack search modifiers differ between tools and
are not verified here, and a silently-ignored date filter would make the report
wrong rather than narrow. The `slack_window` line says exactly that.

Remember Slack carries durable broadcast and ephemeral chat on the same surface
(§4), so you cannot use the system to tell an announcement from chatter. Read
with judgement and quote sparingly.

### 6. Write the report, by project

For each project, in this shape:

- **What happened** — resolved work, with keys and links. Dated.
- **What was decided** — and where the decision lives.
- **What the store says versus what the sources say.** When the project's
  header is `stale=true`, report what the sources say and note that the header
  may be behind. Do not fix it — that is `sb-sync`, which does not exist yet.
- **Coverage.** Sources read, sources unreachable, and any surface the project
  has no claim pattern for. **Absence of findings on a surface with no claim
  pattern is absence of a pattern, not absence of work** — the plan prints
  `no-claim-pattern-for=` precisely so the report cannot imply otherwise.

Then the part that makes this skill worth running early:

- **What the claim patterns got wrong.** Items in `inbox/` from the window that
  clearly belonged to a project, keywords that returned nothing, two projects
  that keep tying. Name the specific `keywords:` or `jira:` line to change. This
  is the cheapest place to discover that a pattern is too vague
  (`docs/design.md` §7, step 3), and the inbox is the instrument.

## Scope

- Default window is two weeks. Honour what they ask for; say when it clamped.
- Default scope is every resident project at root. `--project <slug>` narrows it.
- A project whose every claim pattern is empty will have nothing on any surface.
  That is expected for work still in design (§10 D3) — report it as "no artifact
  trace, by design" and never as inactive.

## What this is not

Not a team debrief. The design is explicit that the article's `/debrief:team` is
a manager's skill with no IC analogue (§5) — this reports the captain's own
work, not their colleagues'.

## Reference

- [`references/sources.md`](references/sources.md) — the surfaces, their exact
  tool names here, the caps, and the traps.
- Shared helpers: `../../scripts/sb-window.sh` (bounded windows and staleness
  spans), `../../scripts/sb-keys.sh` (key extraction), `../../scripts/sb-route.sh list`
  (the parsed claim patterns).
