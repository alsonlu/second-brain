# Transcripts: where they live, what to keep, what it costs to be wrong

## The surface

Transcripts are Google Docs in the captain's **own** Drive, produced
automatically by Gemini in Google Meet. The surfaces are in `docs/design.md` §4;
the capabilities that matter here, from whatever Google Workspace MCP server your
session has:

| Need | Capability |
|---|---|
| find candidate documents | search docs, search Drive |
| read one | read a doc's content |
| what meetings happened when | list events, list calendars |

**Tool names differ between installations** (§4). Read the live tool surface;
never copy a tool name out of another skill.

**Drive is read-only here** (§4). This skill reads. It cannot tidy, rename or
move anything in Drive, and should not suggest that it can.

## Finding them, loosely

At least three naming forms exist in their Drive for the same kind of document:

```
Notes - Weekly Platform Sync
[notes] Weekly Platform Sync
[Notes] Weekly Platform Sync
```

`scripts/sb-meet-doc.sh title` strips these, plus a `Transcript:` prefix and a
trailing occurrence date, and returns one series name and slug. Use it rather
than matching by eye: two spellings treated as two series means one of them
accumulates a cursor and the other quietly does not.

Calendar is the useful cross-check for a series whose document has no parseable
date headings: listing events over the window says when the meeting actually
happened, which gives you the occurrence date to pass by hand.

## The size problem, and the only control available

§5 measured one weekly transcript at **over 16 MB as a single document**, and
§8.5 measured a doc-content read at 3.7–4.2 MB on an ordinary design doc.

**There is no range-read in the inventory.** You cannot fetch the last
occurrence of a series; you fetch the document. So the only lever is *how many
documents a run fetches at all* — which is why the cap in `SKILL.md` is a hard
number and not a suggestion, and why `sb-meet-doc.sh occurrences` prints
`doc_bytes` even on success. A run that pulled 16 MB should say so in its report
rather than let the next run discover it as a rate limit.

Corollary worth stating: **ingesting the oldest occurrence of a long series is
never urgent.** Newest-first, cap, and let the tail wait. The cursor keeps it
reachable.

## What to keep

Keep the things that would otherwise exist nowhere:

- **Decisions.** What was decided, by whom, and what it changes. `--kind
  decision`. Slack and Jira frequently do not have these; a meeting is often the
  only record, which is the entire value of this skill.
- **Commitments with an owner.** "Dana is taking the cutover" is a fact about the
  captain's work. "We should probably look at that" is not.
- **Status that contradicts the store.** A project the header calls pending that
  the meeting treats as shipped. File it, and mention it — that is drift, and
  `sb-sync`'s reference on drift applies.
- **New stakeholders and new surfaces.** A repo, a channel, a person the
  project's claim patterns do not know about. These improve routing for months.

## What to drop

- **Chatter, scheduling, and small talk.** Slack already carries two roles at
  once (§4); a transcript carries five.
- **Restatements of what is already in the store.** The duplicate check in
  `sb-append.sh` will absorb an exact repeat, but a reworded repeat gets through
  and then the store has the same fact twice at two confidence levels.
- **Anything about another team that does not touch their work.** The store is a
  projection of *the captain's* work, not a minutes archive.
- **Verbatim transcript.** Ever. A projection, never a replica (§3).

## Provenance, and the one promotion that must never happen

Every line gets `src:` pointing at the document and `as-of:` set to **the
occurrence's date, not today's.** An occurrence from three weeks ago filed with
today's stamp is manufactured freshness, which is §8.1 with the evidence
destroyed.

A meeting transcript is itself a weak source: Gemini's summary is already one
inference away from what was said, and your condensation is two. So:

- a decision stated plainly in the transcript is a `decision`;
- your reading of what a discussion implied is an `inference`, and stays one
  forever (§8.6). The next pass must not promote it.

When in doubt about which, it is an inference. A visible gap is recoverable; a
plausible wrong answer in the captain's own second brain is not.

## Routing many items with nobody watching

This skill is the heaviest consumer of §6 — many items per run, no human reading
each one. Two consequences:

**`inbox/` is the expected destination for some of it, and that is success.**
Refusing to route is a first-class outcome (§6). An occurrence whose items land
in `inbox/` is the system telling you a claim pattern is missing. Report the
count; do not force a match to drive it to zero.

**Never route a whole meeting to one project.** Meetings cross projects. One
condensation per subject, routed on its own signals. A whole transcript forced
into one project is the silent misroute of §8.2 at five times the size, and the
`↳` reason line will say `named-in-text` for all of it, which is how you would
later fail to notice.
