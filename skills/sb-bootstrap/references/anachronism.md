# The anachronism trap, and how to not fall into it

This file exists because the failure it describes is **convincing**. Every other
failure mode in `docs/design.md` §8 looks wrong when you read the output. This
one reads as a good day's work.

## The worked example, in full

From `docs/design.md` §7:

> A multi-source sweep for a catalog migration returns a dedicated Slack
> channel, three Jira epics and completion kudos — nearly all of it dated
> January–March 2025 and describing the *earlier, narrower retirement of a
> predecessor service*, which finished in March 2025. The current 2026 work is
> different and broader.

Note what the sweep got *right*. There really is a channel. There really are
three epics. The kudos are real. A project card built from that evidence would
be specific, well-cited, and checkable — and it would describe finished work,
listed as active, with keywords drawn from a scope that no longer applies.

And then it gets worse, because the store is load-bearing: those keywords become
a claim pattern, and the claim pattern routes next month's real work into a card
about last year's project. The anachronism does not stay in one file.

## What actually distinguishes the two cases

Not *how old* the evidence is. **Where it stops.**

| Shape | Reading |
|---|---|
| spans 2 years, newest item last week | long-running project. Fine. |
| spans 2 months, newest item 8 months ago | **a completed phase.** The trap. |
| spans 2 years, newest item 8 months ago | a project that stalled, or finished quietly. Ask. |
| one item, last week | too thin to propose anything from. Ask. |

`scripts/sb-vintage.sh` measures exactly this and reports
`shape=bounded-and-finished` for row two. A tight cluster followed by silence is
what "finished" looks like in artifacts, because work that ends stops producing
them.

## The other half: whether they named it

The same dates mean different things depending on one fact.

**The captain named it.** Then the project is real. `src: captain` stands on their word
alone and is never demoted for lack of evidence (§10 D3) — so historic evidence
is not a reason to doubt the project, it is a warning about **scope**. The
likeliest truth is that they are on phase two of something whose phase one is all
the sweep can see. Take the project from them, take the goal and end state from
them, and take the claim patterns from them. Cite the old evidence as background
if it helps; never harvest keywords from it.

**The captain did not name it.** Then historic evidence proposes nothing. Not a weak
project, not a draft — nothing. Offer it in one line as possibly-finished work they
may want in `archives/`, and move on. This is the whole content of
"evidence-assisted, not inference-led": the sweep's job is to enrich and to ask,
never to decide.

## Four habits that keep this from happening

**Date every piece of evidence as you collect it.** Not afterwards. An undated
pile cannot be weighed, and the weighing is the safety mechanism. If a source
gives you no date, that item is not evidence for recency — say so.

**Read the newest item first.** It is the one that tells you whether this is
current. Reading oldest-first builds a narrative that the newest item then has
to argue against, and it usually loses.

**Watch for the word "phase", and for version numbers.** "Phase 2", "v2", "the
new one", "the real migration" in a title is the clearest possible signal that
what you found is the predecessor, not the project.

**Prefer their wording over the evidence's wording, always.** The header's
`project:` line and the `## Goal` should read as they said them. Where the evidence
disagrees with them about scope, they are right and the evidence is probably about
something else.

## Provenance in this skill specifically

Everything here is agent inference until they confirm it, and then it becomes
`src: captain` — because what makes it true is that they said yes, not that the
sweep found it.

That is not a formality. It means:

- a proposal they confirmed is `src: captain`, and `sb-sync` must never later
  demote it for lack of evidence;
- a proposal they did not confirm is **not written**, in any form, anywhere;
- the evidence range goes in the project file's provenance section, so a reader
  in six months can see which era of artifacts the header was built from.
  `sb-new-project.sh --notes` is the place for it.

A project file that does not record the vintage of its own evidence has thrown
away the only thing that would let the next pass catch this mistake.
