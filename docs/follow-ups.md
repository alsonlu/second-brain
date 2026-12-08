# Follow-ups — what is open now that §7 is finished

Steps 0–6 of `docs/design.md` §7 are built: the loader, the initializer, and all
six skills. This file is what is left open, what was deliberately not built, and
what the first weeks of real use are expected to teach.

Nothing here is a known defect. These are decisions waiting on evidence, plus
two that are the captain's to make.

## Raised, not built — `slack:` as a routing tier

The `slack:` claim pattern was added on 2026-10-05, after the captain gave a real
project a channel (`#proj-pipeline-audit`) and found there was nowhere to put it.
What landed: the field in §6, `--slack LIST` on `sb-new-project.sh`, and
`sb-report-plan.sh` rendering `in:#<channel>` per declared channel instead of the
keyword term list. The router parses and reports the field and **routes on none
of it.**

**The open question: an exact channel match arguably belongs in tier 1.** It has
the property tier 1 is built on — a message in `#proj-pipeline-audit` belongs to
that project deterministically, one project matches or none do, no scoring. It
would cover the one surface tier 1 currently cannot see at all: Slack has no Jira
key and no repo, so every Slack item routes today by the weak keyword tier or not
at all. On the evidence in §4 (search is lexical) that is the
largest remaining gap in the contract.

It was not built because it is a change to the resolution order in §6 — the
load-bearing decision in the whole design — and the captain asked for the report
plan, not the router. Deciding it needs their call on:

- **Which rule.** A new tier-1 rule D (exact channel match on an item's own
  channel), or a scored tier-2 signal. Tier 1 means a channel typo claims other
  projects' work silently; tier 2 means it only ever contributes.
- **What the signal even is.** `sb-route.sh` has no `--channel` input today, so a
  caller would have to supply the item's channel. Matching a channel name found
  loose in body text is *not* the same signal and should not share a tier — that
  is lexical again, wearing tier 1's clothes.
- **Shared channels.** `#shared-catalog` can legitimately serve several projects.
  `sb-new-project.sh` refuses a duplicated `jira:` key today precisely because a
  tier-1 conflict sends both projects' items to `inbox/` forever; it deliberately
  does **not** check channel overlap, because `slack:` claims nothing. The day
  the router reads channels, that check has to exist, or a shared channel
  silently breaks two projects at once.

`scripts/tests/test-sb-route.sh` asserts that a channel named in an item's text
does not route. That test fails the moment someone wires channels into the
resolver, which is the intent: the contract changes visibly or not at all.

## Waiting on the captain

- **Running the installer.** `scripts/sb-install.sh` links the skills, registers
  the loader hook and creates the empty store (`README.md`). No agent working in
  this repo may run it against the real `~/.claude/` (`AGENTS.md`), and until the
  captain does, every skill here works and no session starts warm — which is the
  actual ask.

## Tunable and untuned — the things real use will settle

Each of these is a first guess with a knob and a place to look for evidence. None
should be changed without the evidence.

- **Tier 2's thresholds.** `SB_MIN_SCORE` (4) and `SB_MARGIN` (2), with the
  weight table in `scripts/sb-route.sh`'s header. After a few weeks of captures,
  the `inbox/` files are the evidence: items that clearly belonged somewhere are
  the argument for lowering, misroutes for raising.
- **The two tier-2 signals §6 does not name** — a `repos:` match with no key, and
  a `jira:` prefix match with no repo. They exist because tier 1 requires a key
  and some PRs carry none. Scored, never deterministic. If anything
  misroutes, they are the first thing to reconsider.
- **Staleness thresholds.** `SB_STALE_DAYS` (14) drives both the loader's
  `STALE:` marker and `sb-report-plan.sh`'s `stale=`. Fourteen days is the root
  template's own line, so changing one means changing both and the template.
- **Vintage thresholds.** `SB_VINTAGE_CURRENT_DAYS` (30) and
  `SB_VINTAGE_HISTORIC_DAYS` (90) in `sb-bootstrap`. These decide whether a
  proposal is current, quiet or historic, and the `historic` verdict is the one
  that refuses to propose. Too tight and real projects get refused; too loose and
  §7's anachronism gets through. One bootstrap run against their real portfolio is
  the only useful evidence.
- **Per-run caps.** `sb-sync-plan.sh --cap`, `sb-meet-cursor.sh --cap`, and the
  document cap in `sb-meeting-notes`'s SKILL.md. All deliberately small, because
  §8.5 says the rate-limit incident is the run that forgot a bound. Every one of
  them prints what it dropped, so raising a cap is an informed decision rather
  than a hopeful one.

## Deliberately not built

- **No automation of any skill.** No `SessionStart` entry beyond the loader, no
  cron, no daemon. §8.5 is explicit: a source-system call behind a hook is the
  rate-limit incident multiplied by every session. `sb-sync` is the most tempting
  to automate and its test asserts the loader has no path to it.
- **Gmail.** Usually reachable, out of scope for v1 (§12).
- **Any write to a shared surface.** Every source system is read-only by
  decision (§4), including the ones whose write tools exist.
- **Hosting the store anywhere but local git** (§4): local git wins on free
  history, diffable provenance and offline operation.
- **A framework.** Six skills, one routing contract, four shared helpers. There
  is no plugin layer and should not be one.

## Decisions taken while building, worth the captain's glance

These were not in the design; they were taken because the code needed an answer.
Each is reversible, and each is written down where it is implemented.

- **Where a captured fact lands inside a project** — `log.md`, not the project's
  own `CLAUDE.md`, because the latter is loaded into context whenever anything
  under the project is read (§2, nested loading) and an unbounded fact stream in
  it would make every read pay for the whole history. Reasoning in
  `skills/sb-capture/references/store-layout.md`. `sb-sync` and
  `sb-meeting-notes` both write there too.
- **The meeting cursor's shape.** `docs/design.md` §5 specifies a per-document
  watermark on the last occurrence processed. Implemented as the set of
  (document, occurrence) pairs ingested, with the watermark *derived* — because a
  single stored watermark advanced after a newest-first capped run strands every
  older occurrence in that document. Same bug as the file-id cursor, one layer
  down. Full reasoning in `skills/sb-meeting-notes/scripts/sb-meet-cursor.sh`'s
  header; both cases are tested.
- **`as-of:` is restamped only after a complete sweep.** `sb-sync-apply.sh`
  refuses `--restamp` when anything was unreachable, so the old stamp survives
  and the project stays visibly stale. The design says sweeps must declare
  partiality (§8.8); it does not say the restamp is the thing to block. It is the
  only lever that actually prevents a partial sweep from reading as a complete
  one later.
- **Bare `MM/DD/YYYY` is not parsed as an occurrence date.** It cannot be
  distinguished from `DD/MM/YYYY`, so `sb-meet-doc.sh` reports a gap rather than
  misfiling half the year in the skill with no human reading each item. The cost
  is occurrences that need a date passed by hand.
- **`--dest-reason` on `sb-append.sh`.** A caller that bypasses routing must
  state its own reason on the `↳` line, because "captain override" on a line the
  captain never saw is the audit trail lying — which is worse than no audit trail.

## The first weeks, in order

1. The captain runs `scripts/sb-install.sh`. Sessions start warm; the loader's
   banner makes its own absence visible.
2. `sb-project` for each real project. `sb-capture` for everything else.
3. After a fortnight, `sb-report`. It writes nothing, so it is the safe place to
   find out whether the claim patterns work — and a project that reports nothing
   is evidence about its `keywords:`, `jira:` or `slack:` line at least as often
   as about the week.
4. Only then `sb-sync`, on the strength of patterns that have been seen to
   produce right answers. That ordering is §7's whole argument and the reason
   `sb-report` was built first.
5. `sb-meeting-notes` and `sb-bootstrap` when there is a reason to run them.
   Neither is part of the weekly loop.
