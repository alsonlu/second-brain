# AI second brain — design

A PARA-structured personal knowledge workspace that an AI agent reads at the start
of every session, plus the skills that keep it current, so sessions stop starting
cold.

This document is the design of record for this repository. It is adapted from an
independent design derivation dated 2026-09-30, which established the loading
semantics in §2 by experiment and the environment facts in §4 by live call against
the installation it was first built for. Where a claim here rests on an experiment
or a measurement, it says so. Measurements describe that installation; yours will
differ, and the skills are written to check rather than assume.

Status: **all of §7 is built** — steps 0–6: the loader and the initializer, then
`sb-capture`, `sb-project`, `sb-report`, `sb-sync`, `sb-meeting-notes` and
`sb-bootstrap`. The routing contract of §6 is a shared tested helper
(`scripts/sb-route.sh`) rather than prose in six skills. Open questions and the
things deliberately not built are in `docs/follow-ups.md`.

---

## 1. What this is, and the one problem it has to solve

The store is plain markdown in a local git repo, organised PARA-style. Skills read
source systems, route what they find into the store, and read the store back. The
agent is interchangeable; the store outlives it.

The hard part is not the store and not the skills. It is **how the store's root
context reaches a session that starts somewhere else entirely.** The captain's
sessions start inside repository worktrees, not inside the workspace, so nothing
loads the workspace by default. That makes it the highest-risk and least obvious
part of the system, and it fails silently: the workspace can be immaculate while
every session still starts cold, with nothing visibly broken.

## 2. The loading mechanism, established by experiment

Four probes, run in a disposable worktree with `claude -p` and marker tokens:

| Mechanism | Reaches a session started in an arbitrary repo? |
|---|---|
| `~/.claude/CLAUDE.md` | **Yes** |
| Global `SessionStart` hook | **Yes** |
| Project `CLAUDE.md` inside the workspace | No — only when cwd is the workspace |
| `@import` from a repo to an external workspace | **No — structurally impossible** |
| Nested `<project>/CLAUDE.md` | Only after a file under that directory is read |

The `@import` result is the one that forces the design. An absolute path, a
`~`-expanded path, a symlink out of the tree and a `../` traversal were all tried;
**only relative in-tree imports resolve.** So a repo cannot import a workspace
living elsewhere on disk. Copying the root context into every repo would work
mechanically and guarantees drift, which is failure mode §8.1 by construction.

Nested loading does work: reading a file under a directory pulls that directory's
`CLAUDE.md` into context unprompted. That is the second tier of progressive
disclosure, and it is why project detail belongs in
`projects/<slug>/CLAUDE.md` rather than at root.

**Therefore the loader is a global `SessionStart` hook.** Global hooks that print
to stdout are a proven mechanism: their output demonstrably lands in context on
every session, whatever the working directory. The loader is deliberately **not**
a skill: a skill the captain has to invoke to load their context is the
cold-start problem wearing a costume.

### Registering the loader

`scripts/sb-install.sh` does it, and nothing else in this repository touches
`~/.claude/`. It adds one entry to the `SessionStart` array in
`~/.claude/settings.json`, computed from wherever the repository is cloned:

```json
{
  "matcher": "",
  "hooks": [
    {
      "type": "command",
      "command": "'<clone>/scripts/sb-load-context.sh' '<workspace>'",
      "timeout": 10
    }
  ]
}
```

Three notes on that entry. The script lives in **this** repo (the skills repo),
while the store it reads lives at `~/Documents/workspace/second-brain` by default —
the two share a basename and are different things. If the clone moves, the entry
goes stale; `sb-install.sh --uninstall` from the old clone removes it, and the
installer refuses to add a second loader beside a stale one rather than print the
root context twice. And the loader honours `SB_WORKSPACE` over its argument if the
store moves.

## 3. Architecture — five layers

The source article describes four pieces. The fifth is the one §2 forces.

**L1 — Store: the PARA workspace.** Owns what is true about the captain's work, in
durable human-readable markdown: a lean root context; `projects/` for work with an
end state; `areas/` for standing responsibilities; `resources/` for reference;
`archives/` for retired items; and `inbox/` for captures nothing claimed. Does
**not** own source-system truth — the store is a projection, never a replica. Every
fact carries a source and a date, or it is marked as the captain's own assertion.

**L2 — Access: the read boundary.** Owns authenticated reach into source systems
and the discipline of using them: bounded windows, per-source caps, incremental
cursors. Owns the read/write boundary (§4). Holds no durable state except its own
cursors. **Authorization is per-client, not per-environment** — L2's reach differs
between the captain's own session and any agent they spawn, so every skill touching
L2 must check its own surface at runtime rather than assume an inventory (§8.8).

**L3 — Agent: harness plus model.** Owns the loop, owns nothing durable,
deliberately interchangeable. The second brain must work in plain Claude Code with
no firstmate present (§9).

**L4 — Skills: the workflows.** Own the procedures and, critically, the routing
contract in §6. Markdown plus small scripts; no servers.

**L5 — Load: how context reaches a session.** Owns the single question "what does
the agent know before the captain types anything," and the mechanism that
guarantees it. Not a skill — a `SessionStart` hook plus a size budget. Separated
from L1 because §2 shows it is mechanism-specific, non-obvious and silently
failable, and because the store and the loader have different owners (§9).

**Cross-cutting, not a layer: provenance.** Every store fact records `src:` (a URL,
ticket key, PR number, or the literal `captain`) and `as-of:` (a date). A layer
implies a component; this is a field discipline every layer must honour. It is the
mitigation for §8.6.

## 4. Source systems and the read/write boundary

Six source systems, each reached through whatever tool the session has for it.

| Role | System | Typical access path | Boundary |
|---|---|---|---|
| Code reviews | GitHub | `gh` | read-only |
| Tasks | Jira | Atlassian MCP server — `searchJiraIssuesUsingJql`, `getJiraIssue` | read-only |
| Wiki | Confluence | Atlassian MCP server — `searchConfluenceUsingCql`, `getConfluencePage` | read-only |
| Docs / Sheets / Drive | Google Workspace | a Google Workspace MCP server — search docs, read a doc, search Drive, read a sheet | read-only |
| Calendar | Google Calendar | the same server — list events, list calendars | read-only |
| Conversation | Slack | a Slack MCP server — search, read a channel, read a thread | read-only |
| Mail | Gmail | a Gmail search tool | read-only; out of scope for v1 |
| The store | local git repo | filesystem | **read-write — the only writable surface** |

**Every shared surface is read-only, by decision.** Write tools commonly exist for
Jira, Confluence, Docs and Drive and stay out of bounds. Jira writes often carry
process meaning — a description block another tool parses, a transition that moves
work on a board other people read — so a careless write corrupts something
silently. Confluence pages are team artifacts; updating one from a
personal-knowledge skill is the wrong blast radius for the value. Reads are
reversible and writes are not, which is the right property while the routing
schema is still being learned.

Four facts that shape skills built on this table:

- **Slack search is lexical, not semantic**, in the installation this was designed
  against. A project's `keywords:` line is therefore doing real work and a vague
  one returns nothing.
- **Slack carries two of the article's roles at once** (durable broadcast and
  ephemeral chat), so a Slack-reading skill cannot lean on a system boundary to
  tell an announcement worth filing from chatter.
- **Tool names differ between installations.** The same Slack or Google Workspace
  capability is exposed under different names by different MCP servers, and a
  skill that hard-codes one server's names calls tools that do not exist on
  another. Read the live tool surface; never copy tool names from a skill or from
  this table.
- **Local git wins over shared storage** for the store: free history for the
  staleness problem, diffable provenance, offline operation, and no shared-storage
  integration anywhere in the write path.

## 5. The skill set — six skills

The article names seven candidate skills across two figures that disagree with each
other, so the set is derived for an individual contributor rather than adopted; the
article was written for a 60,000-person company and some of its skills are a
manager's. Names carry the `sb-` prefix so they cannot collide with other installed
skills (see `skills/README.md`).

1. **`sb-capture`** — put a fact, decision or link where it belongs, cheaply.
   Resolves the destination by §6, appends rather than rewrites, stamps `src:` and
   `as-of:`, and writes the *reason* for the route on the line (`↳ matched
   jira:CAT-4134`) so a wrong route is auditable rather than invisible. Pure local
   write; touches no source system. Not a journal, not a notes app, and not a home
   for anything that belongs in a repo's `AGENTS.md`.
2. **`sb-project`** — open a project with a routing contract. Interviews first
   (goal, end state, stakeholders, repos, Jira keys), then researches the live
   surfaces within bounds, then emits the claim-pattern header in §6 and registers
   the project at root. Refuses to invent claim patterns it cannot justify: an empty
   `keywords:` line is honest, a guessed one poisons routing for months. Not a
   project-management tool — Jira owns status and is read-only here.
3. **`sb-report`** — what happened over a period, by project. Reads the root
   context for the portfolio, runs each project's declared claim patterns over a
   bounded window, extracts Jira keys from PR titles and branch names with
   `[A-Z]+-[0-9]+` and resolves them so the report says what the work *was*, and
   picks up decisions that only ever happened in Slack. Writes nothing anywhere —
   the safest skill to run often. Explicitly not the article's `/debrief:team`,
   which is a manager's skill with no IC analogue.
4. **`sb-sync`** — refresh the store and surface drift. Re-runs claim patterns over
   a window bounded by each project's `as-of:` stamp, so cost scales with staleness
   and not with corpus size. For anything that does not verify it **flags rather
   than deletes or corrects**, and names which sources it searched. Enforces the
   root-context budget as a loud failure. Skips the commit when nothing changed.
   Never wired into the `SessionStart` hook (§8.5).
5. **`sb-meeting-notes`** — ingest transcripts and route them. Transcripts are
   Google Docs in the captain's own Drive, auto-produced by Gemini in Google Meet,
   named inconsistently across at least three forms (`Notes - <Meeting>`,
   `[notes] <Meeting>`, `[Notes] <Meeting>`) so matching must be loose. **The
   mechanical constraint that defines this skill: recurring meetings accumulate
   into one growing document per series**, appended per occurrence — one weekly
   series measured over 16 MB as a single file. A processed-set cursor keyed on
   file id therefore marks a series done after its first occurrence and silently
   ingests nothing from it again, forever. The cursor must be a **per-document
   watermark** on the last occurrence processed; the unit of work is an
   occurrence, not a file. Hard per-run caps, newest-first.
6. **`sb-bootstrap`** — derive the initial workspace. **Interview-led,
   evidence-assisted**, not inference-led: ask for the portfolio, then sweep to
   enrich what was named and to *propose* what was not, confirming every proposal
   before writing it. **Every proposal carries the date range of its evidence**
   (§7, step 6). Projects with no artifact evidence are legitimate and get
   `src: captain`.

## 6. The routing contract

This determines whether the system works, so it is specified rather than described.
Each `projects/<slug>/CLAUDE.md` opens with:

```
project:  Catalog migration
slug:     catalog-migration
status:   active
as-of:    2026-09-30
src:      captain

# Claim patterns
jira:     <keys, or empty>
repos:    acme/<a>, acme/<b>
slack:    proj-catalog, shared-catalog
keywords: catalog, cms, deprecat
people:   <names>
```

`repos:` entries are `owner/repo` (the whole repo) or `owner/repo:path/` (only that
path; repeatable for one repo, alongside or instead of a plain entry — a plain entry
for the same repo wins). It exists for large monorepos where nearly every PR is
unrelated: GitHub PR search cannot filter by file path, so a scoped repo is searched
repo-wide and **filtered by changed files afterwards**. `sb-route.sh` claims a PR from
a scoped repo only when one of its changed files (`--path` / `--paths-file`) is at or
under a listed path; with no file list supplied the repo match alone is not a claim,
and the tier-3 reason says so. The sync and report plans keep the repo-level
`pr_search=` and add a `pr_path_filter=` line per scoped repo that the agent must
apply to the results (fetch each PR's files, drop those outside the paths). No other
claim pattern has a scoped form.

`slack:` is a comma-separated list of channel names. It is accepted written either
way — `#proj-pipeline-audit` or `proj-pipeline-audit` — and **normalised to the bare
name, lower-case, with no leading `#`.** The sigil is a display convention, so it is
re-added exactly once at query time (`in:#proj-pipeline-audit`) rather than stored and
risked twice. Like every other claim pattern it is never invented: whatever the
captain did not give is written empty, and an empty `slack:` line is honest.

The field exists because this design argues at length that Slack search is
lexical (§4) and that keyword matching is the weak tier — and a project's own channel
is the strongest Slack signal available, so leaving it with nowhere to live meant the
weak tier was the *only* Slack tier. A channel scope and a term list are different
questions, and `sb-report` asks whichever one the header justifies: `in:#<channel>`
per declared channel when `slack:` is set, the `keywords:` term list only when it is
not. It never emits both as though they were one search.

`slack:` is deliberately **not** a routing tier. An exact channel match would be a
strong deterministic signal and arguably belongs in tier 1 beside `jira:` and
`repos:`, but that is a change to the resolution order below, which is the
load-bearing decision in this design. It is recorded in `docs/follow-ups.md` and not
built.

Resolution, in strict order:

1. **Deterministic claim.** An exact `jira:` key match, or an exact `repos:` match
   on a PR whose title carries that project's key. One project matches or none do.
   No scoring, no ambiguity. In the installation this was designed against, 25 of
   the 30 most recently updated PRs carried a Jira key in the title, so this tier
   covered ~83% of GitHub activity.
2. **Weighted score.** Only when tier 1 is silent. Keyword hits, `people:` overlap,
   explicit project mention. Requires a minimum score *and* a margin over the
   runner-up.
3. **Inbox.** No confident match: the item goes to `inbox/` with the candidates it
   considered.

`jira:` accepts full keys (`CAT-4134`) and bare project prefixes (`CAT`). A full key
claims in tier 1 on its own. A bare prefix claims in tier 1 only beside a `repos:`
match; on its own it is a tier 2 signal, because a whole project key is a coarse
claim. Two projects claiming the same key is a store defect, not an ambiguity to
score: the resolver reports it and sends the item to `inbox/`.

Two properties, and both are the point. **Deterministic before probabilistic** —
the article presents weighted scoring as *the* mechanism, but scoring is a guess and
a wrong guess here is invisible (§8.2), so an exact-key tier in front means the
common case is provably right and scoring handles only the residue. And **refusing
to route is a first-class outcome** — tier 3 is why `inbox/` is a top-level
directory. Without it every ambiguous item is forced into a best guess and the
system's error rate becomes unobservable.

A project header with only `repos:` filled in is a thin contract: a project can
have zero GitHub trace and be fully visible in Jira and Slack, so `jira:`, `slack:`
and `keywords:` are load-bearing.

## 7. Build order

The ordering principle is **schema risk, not access risk.** "Infrastructure first"
was already satisfied where this was designed — the source systems were live before
this project existed — so it is a precondition that is met rather than a gate to
wait at. What remains expensive to change late is the routing contract in §6, so
the cheap local loop comes first and proves the schema by real use before anything
writes the store in bulk. Each step stands alone.

**Step 0 — loader, store skeleton, hand-written root context.** *(built)*
Depends on nothing external. Delivers the actual ask — sessions stop starting cold
— with content the captain types themselves, and proves L5 works before any skill
depends on it, which matters because L5 fails silently and is hardest to debug
late. Shipped as `scripts/sb-init-workspace.sh`, `scripts/sb-load-context.sh` and
`scripts/tests/`.

**Step 1 — `sb-capture`.** *(built)*
Depends on nothing external. Second because §6 is the
riskiest schema decision in the design and capture exercises it in the cheapest
possible way: dozens of small, visible routing decisions a week before anything
expensive is built on the schema. Getting the schema wrong here costs an afternoon;
getting it wrong after `sb-bootstrap` has written thirty project files costs a
rewrite.

**Step 2 — `sb-project`.** *(built)*
First step that reads a source system, and the step that
establishes the claim patterns everything downstream depends on. Reads all six
surfaces, which makes for a stronger routing contract than one seeded from PRs
alone.

**Step 3 — `sb-report`.** *(built)*
Before `sb-sync` deliberately, because it is a pure read
and cannot corrupt the store — the safe way to discover whether the claim patterns
work in practice, and the cheapest place to discover that a project's `keywords:`
line is too vague for a lexical search.

**Step 4 — `sb-sync`.** *(built)*
First skill that writes the store on the basis of external
evidence, hence the first that can silently damage it. Goes after `sb-report` has
shown the claim patterns produce the right answers. Three sub-problems recur in any
store updater and are solved once here: deduplication on append, bootstrapping
fallback when the target file is absent, and skip-commit-when-nothing-found.

**Step 5 — `sb-meeting-notes`.** *(built)*
The most rate-limit-exposed skill in the set, so it
should not be the code that discovers the per-run caps; and the heaviest consumer of
§6, processing many items per run with no human in the loop per item, so it wants a
schema validated by steps 1–4.

**Step 6 — `sb-bootstrap`.** *(built)*
**Last, not first** — the most contestable call here, so the whole argument:

- The article's adoption argument does not transfer. `/para-init` earned its place
  by removing a barrier for 60,000 strangers who would abandon the tool rather than
  organise files. The captain is already committed and already knows their portfolio.
- It is the highest-risk skill: it writes the most content, from the weakest
  evidence, into a schema nobody has used yet.
- **Artifact inference is not blind — it is confidently anachronistic, which is
  worse.** The worked example: a multi-source sweep for a catalog migration returns
  a dedicated Slack channel, three Jira epics and completion kudos — nearly all of
  it dated January–March 2025 and describing the *earlier, narrower retirement of a
  predecessor service*, which finished in March 2025. The current 2026 work is
  different and broader. An inference-led bootstrap would have written a
  confident, well-cited project card for finished work and listed it as active. A
  visible gap is recoverable; a plausible wrong answer is not.

So recency and vintage checks are not polish on `sb-bootstrap` — they are what makes
it safe at all. Built last, it inherits a schema proven by five steps of real use
and becomes what it should be: a convenience for a future re-derivation, not the
foundation everything rests on.

## 8. Failure modes

Each of these makes the system quietly useless rather than visibly broken. A second
brain that crashes gets fixed; one that is confidently wrong gets trusted.

### 8.1 Stale confidence
The store says a project is active; it shipped three weeks ago. The agent plans
against a dead project in an authoritative voice, with no signal to the captain.
Prior art states it outright: *"a stale context file is worse than none — it
misleads with false authority."*
*Mitigations.* Mandatory `as-of:` on every project and every fact. The root context
prints its own `as-of:` so age is visible in-session without asking — and the loader
**measures** it rather than printing it, because an instruction next to a date is not
a check. The banner carries the age in days every session, and past the threshold a
deterministic `STALE:` marker fires in the same loud shape as the budget check; an
unparseable or future-dated stamp is reported as unmeasurable rather than read as
fresh. Threshold is `SB_STALE_DAYS`, default 14, matching the two-week line the root
template states for itself. The root context also instructs the agent to distrust
anything past that line and say so out loud. `sb-sync` reports drift as its primary
output.
Local git gives free history, so "when did this become wrong" is always answerable.

### 8.2 Silent misroute
A note lands in the wrong project. It is not lost, it is *filed* — nothing errors,
nothing is missing, and the wrong project quietly accumulates someone else's facts
while the right one looks less active than it is.
*Mitigations.* §6's deterministic-before-probabilistic tiering. Every routed line
records why it was routed. Unroutable items go to `inbox/` rather than a best guess.

### 8.3 Context bloat inverting the benefit
The root context grows, every session pays for it, and past some point it costs more
attention than it saves. The article warns against its own thesis here: *"too many
context files can be detrimental to the agent's performance."*
*Mitigations.* A hard line budget (60), enforced by the loader as a loud failure and
by `sb-sync`. At most 10 active projects resident at root, the rest reachable but
not resident. Archive aggressively; `archives/` exists for this.

### 8.4 The loader silently not firing
The most dangerous one, because it is invisible by construction. The workspace is
immaculate, the skills all work, and sessions still start cold — because nothing
loaded the root context. Nothing is broken; the project has simply had no effect.
*Mitigations.* Use the one mechanism proven to reach arbitrary working directories
(§2) and never attempt the `@import` route. **The hook prints a dated, tagged line,
so its absence is visible in a transcript** — a silent loader and a broken loader
must not look the same. Never copy the root context into individual repos: that
converts this failure mode into §8.1 across N repos.

### 8.5 Rate-limit blast radius
The article's single production incident was a shared cloud storage integration
tripping API rate limits and degrading Meta's *broader* AI dev environments —
collateral damage well outside the tool. At n=1 the scale differs; the shape does
not, because the shared surfaces are often org-wide MCP gateways serving other
engineers.
*Mitigations.* Bounded windows on every read, never a corpus sweep. Per-source caps
per run. Incremental cursors. One pass per source per invocation. And the structural
one: **no source-system call from the `SessionStart` hook, ever** — a hook is the
one piece of code that runs on literally every session, so a shared API behind it is
that incident with the multiplier moved from 60,000 users to 60,000 sessions. The
loader is asserted local by its tests. Supporting figure: a doc-content read on an
ordinary design doc returned 3.7–4.2 MB, so even a single careless Docs read is a
context-and-bandwidth event.

### 8.6 Provenance collapse
The agent writes a summary, later reads its own summary as a source, and writes a
summary of that. Three iterations in, the store asserts things the captain never
said, in their voice, with no trace of where they came from.
*Mitigations.* `src:` is mandatory and distinguishes the captain's own assertions
from a source URL from agent inference. Inference is labelled as inference and is
never promoted to fact by a later pass. `sb-sync` re-verifies against sources, never
against the store. Append-not-rewrite preserves the original wording.

### 8.7 Duplicate-store drift
Three stores plausibly claim personal knowledge: this workspace, firstmate's
`data/captain.md` and `data/learnings.md`, and each repo's committed `AGENTS.md`.
Without an explicit rule the same fact lands in two and rots at different rates.
*Mitigations.* The routing table in §9 is the arbiter, and it is written into the
root context so every session sees it.

### 8.8 Silent authorization divergence
**Authorization is per-client, not per-environment.** A skill run by the captain
reaches six source systems; the same skill run by an agent they spawn may reach one.
Nothing errors — the MCP tools are simply absent, so the skill researches whatever
it can see and produces a confident, thin answer with no indication that
four-sixths of its evidence base was missing. An `sb-project` run this way writes a
header with empty claim patterns, poisoning routing for months without ever looking
like a failure.
*Mitigations.* Every skill touching L2 probes its own tool surface at runtime and
**names the sources it consulted and the sources it could not reach**, in its output
and in whatever it writes to the store. A partial sweep is a legitimate result; an
*undeclared* partial sweep is the failure. Anything written during a degraded run
records which sources were unavailable so `sb-sync` can revisit it. The general
rule: **an absent tool means "I cannot see it from here," never "it does not
exist"** — a distinction a 401 cannot make either.

## 9. The seam with firstmate

Firstmate's first hard rule is *never write to a project*, and this repository is a
firstmate project. So **firstmate cannot own the store or the skills**; every write
to either is the captain's or a crewmate's.

**Dependency direction: firstmate → second brain, read-only. Never the reverse.**
Two independent reasons. Firstmate reads projects freely, so it is a legal and
valuable *consumer* — it would resolve a request to the right project faster and
write better briefs. And a second brain that depended on firstmate to function
could not outlive it: stopping firstmate would stop the captain's context store, so
the choice to keep or drop firstmate would be decided by lock-in. **This is what
makes the loader a plain-harness `SessionStart` hook rather than a firstmate
script.**

Which fact lives where — the arbiter for §8.7, and the table the initializer writes
into the root context:

| The fact answers | Home |
|---|---|
| How should the agent behave? Preferences, working style | firstmate `data/captain.md` |
| Fleet-local operational facts and gotchas | firstmate `data/learnings.md` |
| Durable facts about *this repository's* code | that repo's committed `AGENTS.md` |
| **What is currently true about the captain's work** | **the PARA workspace** |
| Task-scoped notes; investigation findings | that task's backlog item or report |

The middle row is the genuinely empty cell, which is a good sign: this project fills
a gap in an existing scheme rather than overlapping one. Firstmate's `data/` is
gitignored and captain-private, so it is not a substitute for a versioned store —
but it *is* the right home for preferences, and the second brain must not drift into
holding them.

## 10. Decisions

### D1 — Root-context budget, project cap, loader latency *(settled 2026-10-01)*
**~60 lines of root context, at most 10 active projects resident, loader under one
second and strictly local** with no call to any source system. Anchored on the
~30–40 lines prior art converged on for the analogous per-service context file,
doubled because this one carries a portfolio rather than one service. Set
deliberately at step 0 rather than discovered later, because shrinking a root
context the captain has grown used to is a harder conversation than setting the
budget before it grows. Enforced by `sb-load-context.sh` and asserted by its tests;
the initializer's template stays at or under 40 lines, leaving room for the 10
project lines.

**Measurement.** Best of five runs of `sb-load-context.sh` against a 22-line root
context: **29 ms** (darwin 25.6, bash, local filesystem). The ceiling is 1000 ms and
the test asserts it. The registration entry in §2 uses a 10 s timeout, a common
budget for global hooks.

### D2 — Where the workspace lives *(settled 2026-10-01)*
**A plain local git repo at `~/Documents/workspace/second-brain`, deliberately not a
registered firstmate project, with the loader as a global `SessionStart` hook.**
The alternative — registering it as a firstmate project — would make every note
capture a crewmate dispatch under firstmate's first hard rule, destroying the
property `sb-capture` exists for. Keeping it unregistered costs firstmate's
lifecycle machinery and PR hygiene for this store, and buys zero-ceremony captures
plus firstmate-independence (§9). A third option — living inside `~/.claude/` so
the always-loaded global file could reach it — mixes config with content and rests
on an untested assumption about how imports resolve there. **No git remote for the
store, by decision.** It holds unredacted work content. This skills repository is a
different thing and is shareable precisely because the store never enters it.

### D3 — Projects without artifact evidence *(settled 2026-10-01)*
**Yes: a project may exist on the captain's word alone, recorded as `src: captain`.**
Without this the store omits work still in design, which is some of the most active
work there is. The accepted consequence is that **`sb-sync` is forbidden from ever
demoting a project for lack of evidence** — it flags, it does not correct — so
staleness in exactly those projects will only ever be caught by the captain and not
by the tooling. With six systems searchable, a project with no trace in *any* of
them is a stronger signal than one with no PRs, so the flag must say which sources
were searched.

## 11. Repository conventions

```
skills/<name>/{SKILL.md,references/,scripts/}   one directory per skill
scripts/                                        shared helpers
scripts/tests/                                  their tests, colocated
docs/                                           design material for the project
```

Per-skill reference material belongs under the skill, not in the top-level `docs/`,
because skill indexes and installers find skills by the `**/SKILL.md` path and
expect that shape — a skill whose references sit in a shared `docs/` cannot be
installed or published on its own without a restructure. See `skills/README.md`.

The store is never committed here. The `.gitignore` guards all five PARA entries
plus `/CLAUDE.md` so a skill run from this directory by mistake cannot commit the
captain's work content into a shareable repo.

## 12. Out of scope, recorded rather than done

- **Numeric directory prefixes.** The source article's workspace screenshot shows
  `00_inbox`, `01_projects`, `02_areas`, `03_resources`, `04_archives`. They buy
  deterministic ordering; this design skips them for readability. Changing one's
  mind later is a rename plus a one-line change in the initializer.
- **Gmail as a source.** Usually reachable read-only, but the highest-volume,
  lowest-signal-density source of the six and the easiest place to burn the
  rate-limit budget for little return. A later decision with evidence behind it, not
  a v1 omission for lack of access.
- **Any write to a shared surface** (§4).
