---
name: sb-bootstrap
description: Derive an initial second-brain workspace — interviews the captain for their portfolio first, then sweeps the source systems to enrich what they named and to propose what they did not, confirming every proposal before writing it and carrying the date range of its evidence. Use when setting up the workspace from scratch, or re-deriving it after a long gap.
user-invocable: true
---

# sb-bootstrap

Derive the initial workspace.

## Why this is built last, and why that changes how you run it

`docs/design.md` §7 calls this the most contestable ordering call in the design
and then gives the whole argument. The part that matters while you are running
it:

> **Artifact inference is not blind — it is confidently anachronistic, which is
> worse.** A multi-source sweep for a catalog migration returns a dedicated
> Slack channel, three Jira epics and completion kudos — nearly all of it dated
> January–March 2025 and describing the *earlier, narrower retirement of a
> predecessor service*, which finished in March 2025. The current 2026 work is
> different and broader. An inference-led bootstrap would have written a
> confident, well-cited project card for finished work and listed it as active.

Every citation in that card checks out. Nothing looks wrong. **A visible gap is
recoverable; a plausible wrong answer is not.**

So: **interview-led, evidence-assisted.** Not inference-led. The captain's list
is the portfolio; the sweep enriches what they named and *asks* about what they did
not.

## Do this

### 1. Interview first. Do not sweep anything yet.

Ask for the portfolio before you look at any source system, so the sweep is a
lookup rather than a discovery:

1. What are you actually working on right now? Name them.
2. For each: what is it for, in one line?
3. Which of these is nearly done, or finished but not written down anywhere?
4. Anything standing — an ongoing responsibility with no end state? (→ `areas/`)
5. Anything finished you want kept for reference? (→ `archives/`)

**At most ten projects stay resident** (§10 D1). If they name more, that is the
most useful conversation in this whole skill: which ten do they want every
session to pay for? The rest go to `areas/` or `archives/`, and the cap is not
raised.

The per-project interview questions are `sb-project`'s, and they are better than
anything restated here — see
[`../sb-project/references/interview.md`](../sb-project/references/interview.md).

### 2. Sweep, within bounds, and date everything

For each project they named, and for a bounded sweep of what they did not. The
surfaces, the capabilities to look for, the caps and the traps are in
[`../sb-project/references/research.md`](../sb-project/references/research.md)
and [`../sb-report/references/sources.md`](../sb-report/references/sources.md).

Check your own reach first: authorization is per-client, not per-environment
(§8.8). An absent tool means *"I cannot see it from here,"* never *"it does not
exist"* — and in this skill a wrongly-concluded absence becomes a project file.

**Record the oldest and newest date of the evidence for every candidate.** You
cannot run step 3 without them, and step 3 is what makes this skill safe.

### 3. Weigh the vintage of every candidate — before proposing any of it

```bash
scripts/sb-vintage.sh --today 2026-10-05 --label catalog-migration \
  --oldest 2025-01-10 --newest 2025-03-15 --count 7 --named-by-captain
```

This is not a formality. It returns the `verdict=` you must follow:

| verdict | what it means |
|---|---|
| `propose-active` | they named it, evidence corroborates. Propose with the range. |
| `propose-active-with-note` | they named it; evidence has gone quiet. Say so. |
| `propose-active-but-do-not-use-this-evidence-for-scope` | they named it, so the **project** is real — but the evidence is probably an earlier, narrower phase. Take the goal, end state and keywords from **them**, never from this evidence. |
| `propose-as-captain-word` | they named it, no evidence found. Legitimate (§10 D3). `src: captain`, empty claim patterns. |
| `propose-for-confirmation` | they did not name it, evidence is current. One question. |
| `propose-for-confirmation-with-doubt` | they did not name it, evidence has gone quiet. One question, and drop it if they do not recognise it. |
| `do-not-propose` | they did not name it and the evidence is historic. **Do not write a project file.** One line offering `archives/`, as a question. |
| `nothing-to-propose` | nothing named it and nothing supports it. There is no proposal here. |

The distinction that does the work: **evidence that *ends* long ago is the
signal, not evidence that is old.** A project running since 2024 with a PR last
week is a long project. A tight cluster that stops eight months ago is a
finished phase wearing the current project's vocabulary — `shape=`
`bounded-and-finished` names exactly that.

### 4. Show them every proposal, with its evidence range, and wait

**Every proposal carries the date range of its evidence** (§7, step 6). Use the
`evidence_range=` line verbatim:

```
catalog-migration — retire the legacy catalog read path
  evidence: 2025-01-10 to 2025-03-15 (7 items, newest 569 days before today)
  ⚠ that evidence probably describes the earlier predecessor retirement, not this.
    Goal and keywords from you, not from it.
```

A proposal without a date range is not reviewable, and an unreviewable proposal
is how the anachronism gets in. **Confirm every one before writing it** — not
the batch, each one.

### 5. Write them with `sb-project`, one at a time

```bash
../sb-project/scripts/sb-new-project.sh --slug ... --name ... --goal ... \
  --jira ... --repos ... --slack ... --keywords ... --people ... \
  --sources-consulted "jira,github,slack" --sources-unreachable "confluence"
```

Do not write project files by hand. `sb-new-project.sh` enforces the §6 header
shape, the 60-line / 10-project root budget *before* writing, and the refusal on
a claim pattern another project already owns — which matters much more here than
anywhere else, because this is the one skill that creates several projects in one
sitting and a duplicated `jira:` key sends both projects' items to `inbox/`
forever.

**Refuse to invent claim patterns.** An empty line is honest; a guessed one
poisons routing for months (§5). In this skill the temptation is strongest,
because you have just read a lot of evidence — and on a `historic` verdict that
evidence is exactly what you must not harvest keywords from.

### 6. Tell them what you did not do

- candidates you did not propose, and why (one line each);
- sources you could not reach, and therefore what the sweep does not cover;
- projects beyond the resident ten, and where they went;
- every project written with empty claim patterns, which will claim nothing
  until a pattern is justified.

Then: `sb-capture` for the first facts, `sb-report` after a fortnight to find
out whether the claim patterns actually work, and `sb-sync` once they have.

## What this is not

- **Not the way to add one project.** That is `sb-project`, and it is better at
  it. This skill is for deriving a whole workspace, once.
- **Not a licence to write from inference.** It proposes; they decide. Every
  write goes through `sb-new-project.sh` after a confirmation.
- **Not a reason to skip the interview.** The sweep without the interview is
  precisely the inference-led bootstrap §7 rejects, and it fails by being
  convincing.

## Helpers

| Script | Does |
|---|---|
| `scripts/sb-vintage.sh` | the recency and anachronism gate. The reason this skill is safe at all. |
| `../sb-project/scripts/sb-new-project.sh` | every project file and every root registration. |
| `../../scripts/sb-init-workspace.sh` | the store skeleton and root context, if they do not exist yet. |
| `../../scripts/sb-window.sh` | `span`, the one copy of the date arithmetic. |
