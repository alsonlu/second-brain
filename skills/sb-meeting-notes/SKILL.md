---
name: sb-meeting-notes
description: Ingest Google Meet transcripts from the captain's Drive into the second-brain workspace, one meeting occurrence at a time, routed to the project each occurrence belongs to. Handles recurring meetings, which accumulate as one growing document per series rather than one document per occurrence. Use when the captain asks to process, ingest or file their meeting notes or transcripts.
user-invocable: true
---

# sb-meeting-notes

Ingest transcripts and route them.

## Read this before anything else

**Recurring meetings do not produce one document per occurrence. They produce
one growing document per series**, appended to each time the meeting happens.
`docs/design.md` §5 measured one weekly series at **over 16 MB as a single
file.**

Everything that makes this skill hard follows from that sentence:

- **The unit of work is an occurrence, not a file.** A cursor keyed on file id
  marks a whole series done after its first occurrence and then silently ingests
  nothing from it again, forever. Nothing errors; the run reports success.
- **A single "last occurrence processed" date is the same bug wearing a hat.**
  Process the newest occurrence out of a capped run and every older one in that
  document falls behind the watermark, unreachable.
- `scripts/sb-meet-cursor.sh` is the answer to both, and it is not optional.
  **Never maintain a processed-set in your head, in a scratch file, or in the
  store.** Ask the cursor; it keys on (document, occurrence).
- This is the most rate-limit-exposed skill in the set (§8.5), and the heaviest
  consumer of the routing contract — many items per run with no human reading
  each one. Both argue for the same thing: small, capped runs.

## Do this

### 1. Check your own reach

Authorization is per-client, not per-environment (§8.8). The Google Workspace
tools may be entirely absent from your session even though they answer for the
captain. If they are, say so and stop — do not report that the captain has no
transcripts.

The surfaces, the capabilities to look for and the search forms are in
[`references/transcripts.md`](references/transcripts.md). Read it before calling
anything: tool names differ between installations, so never copy one from
another skill.

### 2. Find candidate documents, newest first, and cap hard

Transcripts are Google Docs in the captain's own Drive, auto-produced by Gemini,
and named inconsistently — at least `Notes - <Meeting>`, `[notes] <Meeting>` and
`[Notes] <Meeting>`, so **matching must be loose.** Normalise each title:

```bash
scripts/sb-meet-doc.sh title "[Notes] Weekly Platform Sync"
```

That gives the series name and slug, so two spellings of one weekly are one
series instead of two.

**Cap the number of documents you fetch, per run, and keep it small.** There is
no range-read in the verified inventory: fetching a series document means
pulling all of it, and one of them is 16 MB. Three to five documents is a run.
Say which ones you did not get to.

### 3. Find the occurrences inside each document

```bash
scripts/sb-meet-doc.sh occurrences < document-text
```

One `occurrence=` line per date heading, newest first, with the line range each
covers, plus `doc_bytes` so the run records what it actually pulled.

If `occurrences_found=0`, that is a **gap, not an empty document.** Bare
`MM/DD/YYYY` is deliberately not parsed — it cannot be distinguished from
`DD/MM/YYYY`, and guessing would misfile half the year silently in the one skill
with no human in the loop. Read the top of the document and supply the date.

### 4. Ask the cursor what is actually pending

```bash
scripts/sb-meet-cursor.sh pending --doc <drive-file-id> \
  --occurrences 2026-09-22,2026-09-15,2026-09-08 --cap 2
```

`pending=` lines are the work, newest first. `deferred=` is what the cap
excluded — **it is still pending and still reachable**, and your report must say
it was deferred rather than implying the series is caught up.

`pending_total=0` means every occurrence *currently in the document* is
ingested. It does **not** mean the document is done. The cursor will not answer
that question, because for a growing series it has no correct answer.

### 5. Condense and route each occurrence separately

One occurrence is one unit of work. For each:

- **Condense.** A projection, never a replica (§3): what was decided, what
  changed, who owns what — a few sentences and a `src:` pointer to the document,
  never a transcript paste. A 16 MB document must not become a 16 MB store.
- **Route it** with the shared resolver, and give it the signals the occurrence
  actually carries:

```bash
../../scripts/sb-route.sh resolve --text "<the condensation>" \
  --person "dana" --person "raj" --title "<series name>"
```

- **File it** with `sb-capture`'s appender, stamped with the *occurrence's* date,
  not today's:

```bash
../sb-capture/scripts/sb-append.sh --kind decision \
  --text "<the condensation>" --src "<drive url or file id>" --as-of 2026-09-15
```

A meeting usually produces more than one item and they do not all belong to one
project. Route each separately; a whole meeting forced into one project is the
silent misroute of §8.2 at five times the size.

**Most of a transcript is not worth filing.** Chatter, scheduling, and
restatements of things already in the store are noise. What to keep and what to
drop is in [`references/transcripts.md`](references/transcripts.md).

### 6. Mark each occurrence only after it is filed

```bash
scripts/sb-meet-cursor.sh mark --doc <drive-file-id> --occurrence 2026-09-15
```

**Per occurrence, after that occurrence is filed.** Not per document, and not up
front. A crash between step 5 and step 6 re-ingests one occurrence, which
`sb-append.sh`'s duplicate check absorbs. A crash after marking a document loses
the rest of the series forever.

### 7. Report what you did and what you did not

- occurrences ingested, per series, with where each item routed;
- anything that went to `inbox/` — that is the routing contract telling you a
  claim pattern is missing, not a failure;
- documents not fetched because of the per-run cap;
- occurrences deferred by `--cap`;
- `occurrences_found=0` documents, by name, so the gap is visible;
- sources you could not reach at all.

## What this is not

- **Not a transcript archive.** The store holds condensations and pointers. The
  transcript stays in Drive, which is its home and is read-only here (§4).
- **Not a hook, and not a cron job.** Caps are per run because a run is a
  deliberate act. Automating this is the §8.5 rate-limit incident with no one
  watching.
- **Not a router.** It calls `../../scripts/sb-route.sh`. It does not decide
  routing itself, and it does not get its own rules.

## Helpers

| Script | Does |
|---|---|
| `scripts/sb-meet-cursor.sh` | the per-occurrence cursor. The reason this skill is correct. |
| `scripts/sb-meet-doc.sh` | loose title normalisation; occurrence boundaries and document size. |
| `../../scripts/sb-route.sh` | the routing contract. One implementation, called never copied. |
| `../sb-capture/scripts/sb-append.sh` | every store write, with provenance and duplicate absorption. |
