# Skill layout convention

All six skills in `docs/design.md` §5 are built, in the build order §7 argues
for: `sb-capture`, `sb-project`, `sb-report`, `sb-sync`, `sb-meeting-notes`,
`sb-bootstrap`. What was deliberately left open — and why — is in
[`../docs/follow-ups.md`](../docs/follow-ups.md).

The build order is not decoration. Each later skill leans on a guard the earlier
ones proved: `sb-sync` writes only through `sb-capture`'s appender, so it has no
code path that rewrites a line; `sb-meeting-notes` and `sb-bootstrap` both call
helpers rather than restating rules. Read §7 before reordering anything.

One directory per skill:

```
skills/<name>/SKILL.md        the skill itself
skills/<name>/references/     reference material that skill loads on demand
skills/<name>/scripts/        helpers only that skill calls
```

Two rules, and the reason for each.

**Per-skill reference material lives under the skill, never in the top-level
`docs/`.** Skill indexes and installers find skills by the `**/SKILL.md` path and
expect `<name>/{SKILL.md,references/,scripts/}`. A skill whose references sit in
a shared `docs/` cannot be installed or published on its own without being
restructured first.
Top-level `docs/` is for design material about the project as a whole — see
[`../docs/design.md`](../docs/design.md).

**Names carry the `sb-` prefix.** Skills from many sources share one namespace, and
an ambiguous name returns every match, so a bare `/report` or `/capture` would
collide. The six planned names are in `docs/design.md`.

Helpers shared by more than one skill live in the top-level `scripts/`, with
their tests in `scripts/tests/`.

## Shared helpers, and why they are shared rather than described

| Helper | Shared by | Why it is not prose in three SKILL.md files |
|---|---|---|
| `scripts/sb-route.sh` | `sb-capture`, `sb-project`, `sb-report`, `sb-meeting-notes` | The routing contract (`docs/design.md` §6) is the load-bearing decision in the design. Three prose copies drift into three behaviours, and a misroute is invisible rather than wrong-and-visible (§8.2). One tested implementation; `list` and `resolve` modes. |
| `scripts/sb-keys.sh` | `sb-route`, `sb-report` | `[A-Z]+-[0-9]+` over titles and branch names, with one boundary rule and one documented decision about shape-alikes. |
| `scripts/sb-window.sh` | `sb-report`, `sb-sync`, `sb-bootstrap`, the loader | Bounded windows are structural (§8.5), not stylistic. Also `span`, so staleness, header age and evidence vintage are all measured by the same arithmetic. |
| `skills/sb-report/scripts/sb-report-plan.sh` | `sb-report`, `sb-sync` | The exception to the table's own rule, deliberately: the query shapes stay in `sb-report` and `sb-sync` calls them with its own per-project window. A second query-builder would drift, and then "sb-report found nothing" and "sb-sync found nothing" would stop meaning the same thing. |
| `skills/sb-capture/scripts/sb-append.sh` | `sb-capture`, `sb-sync`, `sb-meeting-notes` | Every store write goes through one appender, so append-never-rewrite, `src:`/`as-of:` stamping and duplicate absorption hold for skills with no human reading each item. |

Inside a SKILL.md, `scripts/<name>` means that skill's own helper and
`../../scripts/<name>` means a shared one.

## Tests

All tests live in `scripts/tests/` and run from one command —
`scripts/tests/run-tests.sh` — including the tests for per-skill helpers.
A skill's `scripts/` directory holds the helper; its test sits with every other
test, because one command that runs everything is worth more than a tidier tree.
