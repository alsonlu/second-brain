# What counts as drift, and what is noise

`sb-sync` exists to answer one question per project: **is what the store says
still true?** The value is entirely in getting the threshold right. Flag too
little and the store rots quietly, which is §8.1. Flag everything and the
captain stops reading the output, which is §8.1 again by a slower route.

## Five kinds worth a line

**1. The header's claim has been overtaken.** The header says the cutover is
pending; a PR merged it three weeks ago. This is the core case: a specific,
dated, checkable contradiction. Flag it with the evidence and its date.

**2. Status moved somewhere else.** The Jira epic is Done, or Closed, or moved
to a board the store has never heard of. Jira owns status and is read-only here
(§4), so the store is downstream of it by design — say what Jira says and let
the captain decide what the project card should say.

**3. A claim pattern has stopped claiming.** A `repos:` entry with no activity
in the window while the project is plainly moving elsewhere; a `jira:` prefix
that now returns another team's work. This is drift in the *contract*, not in
the project, and it is the most valuable thing this skill finds, because a
broken claim pattern misroutes silently (§8.2).

**4. The project finished and nobody told the store.** Completion kudos, a
closed epic, a channel that went quiet in April. Flag it as a candidate for
`archives/` — **and do not archive it.** Archiving is the captain's call; a
script that archives on evidence-absence is exactly how a live project
disappears.

**5. Something true turned up that the store does not have.** A decision in a
thread, a new stakeholder, a repo the work moved into. Record it as a `--found`
with its own `src:`, not as a drift flag: it is an addition, not a
contradiction.

## Three kinds that are noise

**Churn inside the window.** Five PRs in a repo the header already claims is not
drift, it is the project working. `sb-report` is the skill for "what happened";
this one is for "what the store gets wrong."

**Wording that differs from the header's wording.** The header says "retire the
legacy catalog read path" and Jira says "Catalog migration — phase 2."
Those agree. Do not generate a flag out of a paraphrase.

**Absence on a surface the project has no claim pattern for.** The plan prints
`no-claim-pattern-for=` for exactly this. Nothing found on a surface that was
never asked a question is not a finding, and writing it as one trains the
captain to ignore the output.

## The one to be slowest about

**No trace anywhere is not a dead project.** Three much more likely
explanations, in order:

1. the claim patterns are too narrow — the most common, and the thing to check
   first;
2. the work lives on a surface this run could not reach (§8.8), which is why
   `--unreachable` exists and why it blocks the restamp;
3. the project is real, active, and simply does not generate artifacts. Design
   work and conversations leave no PRs. `src: captain` is a legitimate, recorded
   state (§10 D3) and is **never** demoted for lack of evidence.

Only after all three have been considered is "this may be finished" worth
raising — as a question to the captain, in their own terms, not as a store write.

## Provenance, which is not optional here

Every line this skill writes carries `src:` and `as-of:`, and the distinction
between the two kinds matters more in `sb-sync` than anywhere else:

- `--found` is a **fact**, and needs its own `src:` — the ticket, the PR, the
  thread. It is evidence someone else can check.
- `--drift` is an **inference**: your reading of the gap between the store and
  the sources. It is labelled `inference` in the store forever and **must never
  be promoted to fact by a later pass** (§8.6). The next sync run reads these
  lines too; a run that treats last week's inference as this week's evidence
  launders a guess into the record.

The store is a projection, never a replica (§3). A flag is a sentence and a
pointer, not a copy of the ticket.
