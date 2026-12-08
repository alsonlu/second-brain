---
name: sb-capture
description: File one fact, decision or link into the second-brain PARA workspace, routed to the project that claims it and stamped with its source and date. Use when the captain says to remember, note, capture or file something, or drops a link or a decision worth keeping. Writes only to the local workspace and touches no source system.
user-invocable: true
---

# sb-capture

Put a fact, decision or link where it belongs, cheaply. One capture should cost
a sentence, not a conversation.

This is the cheapest possible exercise of the routing contract
(`docs/design.md` §6) — dozens of small, visible routing decisions a week,
before anything expensive is built on the schema. If the routing is wrong, this
is where it should become obvious.

## What it is not

- **Not a journal or a notes app.** One fact per capture, condensed.
- **Not a home for repo knowledge.** Durable facts about a repository's code go
  in that repo's committed `AGENTS.md`. Agent behaviour and preferences go in
  firstmate's `data/captain.md`. If the fact is not *what is currently true
  about the captain's work*, it does not belong here.
- **Not a replica.** The store is a projection: a short condensation plus a
  `src:` pointer, never a mirrored copy of the ticket, page or thread.

## Do this

1. **Condense.** One sentence that will still mean something in six months.
   Prefer the captain's own words over a paraphrase.
2. **Establish `src:`.** A ticket key, a PR URL, a Confluence or Slack link, or
   the literal `captain` when they are simply telling you. `src: captain` is
   legitimate on their word alone and is **never** demoted for lack of evidence.
   If the capture is your own reading of something rather than something stated,
   it is `--kind inference` — and it stays labelled as inference forever. Never
   promote an inference to a fact on a later pass.
3. **Append it.** One command does the routing and the write, so the reason
   written to the file is the reason the resolver actually gave:

   ```bash
   scripts/sb-append.sh \
     --text "Checkout stops reading the legacy catalog on Nov 1" \
     --src CAT-4134 --kind decision --jira CAT-4134
   ```

   Pass every signal you actually have — `--jira`, `--repo`, `--title`,
   `--branch`, `--person`, `--mention`. They are what let tier 1 fire. A capture
   with a Jira key is routed deterministically; a capture with only prose is
   scored, and may well be refused.
4. **Report the route and its tier, out loud.** Say where it landed and why:
   "filed to `projects/catalog-migration` — matched `jira:CAT-4134`". The
   captain is the only check on a misroute, and they can only check it if you say.
5. **If it went to `inbox/`, say that plainly and do not apologise for it.**
   Refusing to route is the designed outcome, not a failure. Report the
   candidates it considered. If one of them *should* have claimed it, the fix is
   that project's `keywords:` line — offer it, do not silently re-file.

## Overriding the route

When the captain says it belongs somewhere else, file it there:

```bash
scripts/sb-append.sh --text "..." --src captain --dest projects/checkout-latency
```

That records `filed here by hand (captain override, not a pattern match)` on the
line, so it never looks like evidence that the claim patterns worked. Their
override is also a signal about their claim patterns — if they override the same
route twice, say so and suggest the pattern change.

## Rules the script enforces so you cannot forget them

- **Appends, never rewrites.** Existing lines are never touched.
- **`src:` is required.** There is no default. "I do not know" is `--src
  unknown`, said out loud.
- **Every line carries the reason it was routed there** (`↳ matched
  jira:CAT-4134`), so a wrong route is auditable instead of invisible.
- Facts land in `projects/<slug>/log.md`, not in the project's `CLAUDE.md` —
  that file is loaded into context whenever anything under the project is read,
  so it stays lean. See [`references/store-layout.md`](references/store-layout.md).
- An identical text-and-source already on the record is reported as a duplicate
  and nothing is appended.

## Sources

This skill reads **nothing** — no Jira, no Slack, no GitHub. It is pure local
write, which is what makes it safe to run constantly and what makes it work
identically for an agent with none of the captain's authorizations
(`docs/design.md` §8.8).

If you are capturing something you *did* read from a source system in this same
session, and some of those systems were unreachable, pass
`--sources-unreachable jira,slack`. A partial sweep is a legitimate result; an
undeclared one is the failure.

## Preview before writing, when it matters

`--dry-run` prints the destination and the exact lines without writing. Worth it
for a capture the captain dictated carefully, or when you are unsure of the
route.

## Reference

- [`references/store-layout.md`](references/store-layout.md) — where each kind
  of capture lands, and why `log.md` and not `CLAUDE.md`.
- The routing contract itself is deliberately **not** restated here. Three
  skills resolve routes and three prose copies would drift into three
  behaviours, so the tiers, the weights and the reasoning live in one place
  each: the contract in `docs/design.md` §6, the implementation and its weight
  table in the header comment of `../../scripts/sb-route.sh`.
- When the item is a PR, pass its changed files (`--path`, repeatable, or
  `--paths-file`) beside `--repo`: a project's `repos:` may be path-scoped, and a
  scoped repo is not claimed without them.
