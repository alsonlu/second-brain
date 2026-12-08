# Project agent memory

This file is the project's committed home for project-intrinsic agent knowledge: build, test, release, architecture, and sharp-edge notes that should travel with the code.

This repo holds **skills and scripts only**. The PARA workspace they operate on lives at
`~/Documents/workspace/second-brain` and is never committed here. The design of record is
[`docs/design.md`](docs/design.md) — read it before changing the loader, the routing contract, or
the build order; its decisions D1–D3 are settled captain calls, not defaults to revisit.

## Boundaries that are easy to cross by accident

- **Never create, populate or touch `~/Documents/workspace/second-brain`.** The captain and their
  skills write that store; nothing in this repo does. Exercise `scripts/sb-init-workspace.sh`
  against a `mktemp -d` path only — it defaults to the real path when given no argument.
- **Never edit anything under `~/.claude/`.** Registering the `SessionStart` hook is the captain's
  own action, by running `scripts/sb-install.sh`. Exercise it only with `HOME` set to a
  `mktemp -d` path, as its test does — it writes the real `~/.claude/` and store otherwise.
- **Never add a git remote or push.** Publishing this repo is the captain's call; the store it
  operates on is local-only by decision (`docs/design.md` D2).
- The root-context template in `scripts/sb-init-workspace.sh` is fixed overhead every session
  pays. It must leave **≥ 20 lines of headroom** inside the 60-line budget (so ≤ 40 lines) for the
  captain's 10 project lines and their own prose; its test asserts the headroom, not a line count.
  Add content to `docs/design.md` and point at it from the template, not the other way round.
- `scripts/sb-load-context.sh` runs on **every** session. It must stay strictly local, under 1 s,
  and exit 0 on every path; a source-system call behind a hook is the rate-limit failure mode in
  `docs/design.md` §8.5. Its test asserts all three.
- **No skill is ever automated — no hook, no cron, no daemon.** Only the loader runs unprompted.
  `sb-sync` is the most tempting to wire up and the one §8.5 most forbids; its test asserts the
  loader has no path to it.
- **Every store write goes through `skills/sb-capture/scripts/sb-append.sh`.** That is what makes
  append-never-rewrite, `src:`/`as-of:` stamping and duplicate absorption hold in `sb-sync` and
  `sb-meeting-notes`, which have no human reading each item. Do not add a second writer.
- **The routing contract has exactly one implementation: `scripts/sb-route.sh`.** Every skill
  that routes calls it; none of them restates the tiers or the weights in prose. Three copies drift
  into three behaviours and a misroute is invisible rather than wrong-and-visible (§8.2). Change
  the resolver and its tests, never a skill's description of it. Its header comment is the
  authoritative weight table. **`slack:` is parsed by the resolver and scores in no tier** —
  that is deliberate, not an oversight; the open question and what deciding it needs are in
  [`docs/follow-ups.md`](docs/follow-ups.md), and a test asserts the current behaviour so the
  contract can only change visibly.
- Every script here must run with **no source system reachable** — authorization is per-client,
  so an agent sees a different surface than the captain does (§8.8). The skills' `SKILL.md` files
  tell the agent to read sources; the scripts never do, and each test suite asserts that.

## Working here

- Tests: `scripts/tests/run-tests.sh` — no arguments, no network, all fixtures under `$TMPDIR`.
  Every test, including those for per-skill helpers, lives in `scripts/tests/` so one command
  runs everything.
- Skill layout convention, the shared-helper table, and why neither is negotiable:
  [`skills/README.md`](skills/README.md).
- **All of `docs/design.md` §7 is built — steps 0–6, all six skills.** What is still open, what
  was deliberately not built, and the decisions taken while building that the design did not make
  are in [`docs/follow-ups.md`](docs/follow-ups.md). Read it before changing a threshold or a cap:
  each one is a first guess with a documented place to look for evidence.
- Three traps worth knowing before you touch the skill that owns each, all with their reasoning in
  the script header and both halves tested: the recurring-meeting cursor must key on (document,
  occurrence) and derive its watermark, or a growing series silently stops being ingested
  (`sb-meet-cursor.sh`); `as-of:` must not be restamped after a partial sweep, or a project reads
  as verified having not been looked at (`sb-sync-apply.sh`); and evidence that *ends* long ago is
  the anachronism signal, not evidence that is merely old (`sb-vintage.sh`).
- A root `/CLAUDE.md` is gitignored on purpose, so the workspace's root context can never be
  committed into this shareable repo. The side effect: the `CLAUDE.md` `@AGENTS.md` pointer is
  local-only and absent from a fresh clone, so **`AGENTS.md` is the file to read and to update.**

## Maintaining this file

Keep this file for knowledge useful to almost every future agent session in this project.
Do not repeat what the codebase already shows; point to the authoritative file or command instead.
Prefer rewriting or pruning existing entries over appending new ones.
When updating this file, preserve this bar for all agents and keep entries concise.
