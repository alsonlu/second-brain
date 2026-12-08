---
name: sb-project
description: Open a new project in the second-brain PARA workspace with a routing contract — interview the captain, research the live sources within bounds, then write the claim-pattern header and register the project at root. Use when they say they are starting a new project, want to add or track a project, or ask to set one up in their second brain.
user-invocable: true
---

# sb-project

Open a project with a routing contract. This is the skill that establishes the
claim patterns everything downstream depends on, so the cost of a careless run
here is paid for months by `sb-capture`, `sb-report` and `sb-sync`.

Two rules shape the whole procedure, and they are in this order on purpose.

> **Interview first, research second.**
> **Refuse to invent a claim pattern you cannot justify.**

## Why interview first

Artifact inference is not blind — it is *confidently anachronistic*, which is
worse. `docs/design.md` §7 records the worked example: a multi-source sweep for
a catalog migration returns a dedicated Slack channel, three Jira epics and
completion kudos, nearly all of it from January–March 2025 and describing an
*earlier, narrower* retirement that finished in March 2025. The current 2026
work is different and broader. A research-led run would have produced a
confident, well-cited project card for finished work and filed it as active.

So the captain's answers are the frame, and research only ever *enriches what they
named* or *proposes* something for them to confirm. Never the reverse.

## Step 1 — interview

Ask, and wait for answers. Do not research between questions. The full question
set with the reason for each is in
[`references/interview.md`](references/interview.md); the short form is:

1. What is the project, in your words? (→ `project:`, and the slug)
2. What is it for — one line? (→ the root portfolio line)
3. How will you know it is done? (→ end state)
4. Which Jira keys or epics? (→ `jira:`)
5. Which repos? (→ `repos:`)
6. Who else is on it? (→ `people:`)
7. Does it have a Slack channel of its own? (→ `slack:`)
8. What words would someone use in Slack when they talk about it? (→ `keywords:`)

If they do not know an answer, that answer is **empty**. Say so and move on.

## Step 2 — check your own reach, then research within bounds

**Probe your own tool surface before you research, and say what you found.**
Authorization is per-client, not per-environment (`docs/design.md` §8.8): the
same skill reaches six source systems for the captain and possibly one for an
agent they spawned. Nothing errors — the tools are simply absent, and an
undeclared partial sweep produces a confident, thin header that poisons routing
for months while looking like a success.

An absent tool means *"I cannot see it from here,"* never *"it does not exist."*

Then research only what they named, within hard bounds. The surfaces, the
capabilities to look for, the bounds and the traps are in
[`references/research.md`](references/research.md). Read it before calling
anything — tool names differ between installations, and one careless Docs read
returns 4 MB.

Every run reports: **the sources it read, and the sources it could not reach.**
Both go into the project file.

## Step 3 — propose the claim patterns, and justify each one

Show them the patterns you intend to write, each with the evidence behind it:

```
jira:     CAT-4134, CAT      ← CAT-4134 is the epic you named; CAT is its project
repos:    acme/content       ← 6 of your last 10 PRs there carry CAT- keys
slack:    proj-catalog       ← the channel you gave me
keywords: catalog, cms, deprecat  ← your words, plus the stem of the channel name
people:   dana, raj          ← the two reviewers on those PRs
```

**A pattern you cannot justify in one clause does not get written.** An empty
`keywords:` line is honest; a guessed one poisons routing for months (§5).

Three specific refusals:

- **Do not guess a Jira project key from a repo name.** A wrong `jira:` line
  makes tier 1 claim another project's work deterministically — the worst kind
  of misroute, because it is silent and confident.
- **Do not pad `keywords:` to look thorough.** Slack search is lexical (§4),
  so a vague keyword is not a weak signal but a wrong one, and two projects
  with overlapping keywords send everything they both match to `inbox/` (§6
  needs a margin).
- **Do not invent `people:` from a Slack channel's member list.** Membership is
  not involvement.
- **Do not guess `slack:` from a keyword.** A channel they did not name is a
  channel that may not exist, and `sb-report` turns this field into a scoped
  query — a wrong channel returns nothing and reads as a quiet fortnight. An
  empty `slack:` line is honest: the report then falls back to the `keywords:`
  term list and says that it did.

A project with every pattern empty is a legitimate, recorded state — `src:
captain` stands on their word alone and is never demoted for lack of evidence
(§10 D3). It will claim nothing on its own and is reached by name. Say that out
loud so they know what they are getting.

## Step 4 — write it

```bash
scripts/sb-new-project.sh \
  --slug catalog-migration --name "Catalog migration" \
  --goal "retire the legacy catalog read path" \
  --end-state "no service reads the legacy catalog" \
  --jira "CAT-4134, CAT" --repos "acme/content" \
  --slack "#proj-catalog" --keywords "catalog, cms, deprecat" \
  --people "dana, raj" \
  --sources-consulted "jira, github, slack" --sources-unreachable "confluence"
```

Use `--dry-run` first and show them the header. They are the only check on a wrong
claim pattern before it starts routing.

The script refuses rather than damages. It will not write if:

- a Jira key is **already claimed by another project** — that duplicate would
  make tier 1 refuse for *both* and send every matching item to `inbox/` forever;
- the root context would exceed **60 lines** or **10 resident projects** (§10
  D1). Archive one first. Do not raise the budget — every session pays for that
  file, and §8.3 is context bloat inverting the whole benefit;
- a keyword is shorter than three characters, which given lexical search is a
  pattern that matches everything and claims nothing;
- a `--slack` value is not shaped like a channel name — `#` is optional and
  stripped, but a space or a mid-name `#` means something other than a channel
  was pasted in, and a channel scope that can never match is invisible;
- the slug already exists.

A refusal is information. Relay it with the reason, and fix the cause rather
than working around it.

## Step 5 — tell them what to do next

- The project is registered at root, so the **next** session sees it. This one
  already has the old root context in its window.
- The first captures into it will show whether the patterns work. That is what
  `sb-capture` is for, and an item landing in `inbox/` that should have been
  claimed is a patterns problem, not a capture problem.
- `sb-report` over the first couple of weeks is the cheapest way to find out
  that a `keywords:` line is too vague.

## What this is not

Not a project-management tool. Jira owns status, and Jira is read-only here
(§4) — every shared surface is, by decision. This skill writes exactly two
places, both local: `projects/<slug>/CLAUDE.md` and the root `CLAUDE.md`.

## Reference

- [`references/interview.md`](references/interview.md) — the questions, and what
  each one is for.
- [`references/research.md`](references/research.md) — the six surfaces, the
  capabilities to look for, the bounds, and the traps.
- The routing contract is not restated here. It lives in `docs/design.md` §6 and
  in the header of `../../scripts/sb-route.sh`, which implements it.
