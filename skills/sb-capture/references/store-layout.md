# Where a capture lands, and why

The PARA shape is fixed by `docs/design.md` §3. This file records the one thing
the design leaves open: *which file inside a destination a capture appends to.*

## The rule

| Route | File |
|---|---|
| `projects/<slug>` | `projects/<slug>/log.md` |
| `areas/<slug>`, `resources/<slug>` | `<dest>/log.md` |
| `inbox` | `inbox/<YYYY-MM>.md` |

## Path-scoped `repos:` entries

In the header's `repos:` line, `owner/repo` claims a whole repo and
`owner/repo:path/` claims only that path of it (repeat the entry for several
paths; a plain entry for the same repo wins). Example:
`repos: acme/content:ingest-api/, acme/content:jobs/`. Routing
needs the item's changed files to honour it — see `docs/design.md` §6.

## Why not the project's `CLAUDE.md`

§6 puts the claim-pattern header at the top of `projects/<slug>/CLAUDE.md`, so
that file is the obvious-looking place to append facts to. It is the wrong one.

§2 established by experiment that reading *any* file under a directory pulls
that directory's `CLAUDE.md` into context unprompted. That is the design's
second tier of progressive disclosure and the reason project detail lives there
at all. It also means an append-only fact stream in that file would be loaded in
full every time the agent so much as reads one file under the project — context
bloat inverting the benefit (§8.3), one directory at a time.

So the two files have different jobs:

- **`CLAUDE.md`** — the claim-pattern header, the goal, the end state, the
  current curated state. Lean, rewritten in place as the state changes, read
  often and automatically.
- **`log.md`** — the append-only stream with full provenance. Grows without
  bound, which is fine, because nothing loads it automatically. Read when
  someone asks what happened.

A consequence worth knowing: a fact in `log.md` is *recorded* but not
*resident*. Promoting something from the log into the project's curated state is
a human judgement, and when it happens the log line stays exactly where it is —
append-not-rewrite means the original wording survives the summary
(`docs/design.md` §8.6).

## Why the inbox is monthly

`inbox/` is where refused routes go, and the point of a refused route is that
someone looks at it. One file per month stays reviewable and makes "the inbox
from the week I was on holiday" findable. One growing file would not; one file
per item would turn a review into forty file opens.

The inbox is also the system's error-rate meter. Each line carries the
candidates the resolver considered and why it declined, which makes a too-vague
`keywords:` line visible as a pattern rather than as a one-off.
