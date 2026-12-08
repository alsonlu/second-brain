# The interview

Ask these before researching anything. Each question exists because it fills a
field that routing or reporting depends on, and a field the captain can answer
in one sentence and research can only guess at.

Wait for answers. Do not sweep between questions — a half-researched question
turns into a leading one, and their answer is then partly yours.

## The questions

**1. What is this project? Say it the way you would say it to a colleague.**
→ `project:` and the slug. Their phrasing matters: it is what they will type when they
later say "put this in the catalog thing," and it is the string an explicit
mention matches on.

**2. What is it for, in one line?**
→ the root portfolio line, printed verbatim into a 60-line budget every session.
One line is a hard constraint, not a style preference. If their answer is three
sentences, offer a one-line condensation and let them correct it.

**3. How will you know it is done?**
→ the end state. This is what makes it a *project* rather than an area
(`docs/design.md` §3): work with an end state goes in `projects/`, standing
responsibility with no end state goes in `areas/`. If they cannot name an end
state, ask whether this is really an area. Getting that wrong means a project
that can never be archived, which is failure mode §8.1 with no exit.

**4. Which Jira keys or epics?**
→ `jira:`. The highest-value field in the header: in the installation this was
designed against, §6 measured a Jira key in the title of 25 of 30 recently
updated PRs, so this one field carried ~83% of GitHub activity
deterministically. Ask for epics as well as keys — a bare project key (`CAT`) is
a legitimate entry and covers child issues they have not created yet.

**5. Which repos?**
→ `repos:`. Expect `owner/name`. Worth asking even when they name Jira keys: a
repo plus a key is tier 1, and a repo alone still scores.

**6. Who else is working on it?**
→ `people:`. Names as they appear in Slack and on PRs. This field is weak
individually (one point) and valuable in combination, and it is how a decision
that only ever happened in a thread gets attributed later.

**7. Does this project have a Slack channel of its own?**
→ `slack:`. Ask before the keywords question, because the answer changes how much
the keywords have to carry: with a channel, `sb-report` asks `in:#<channel>` and
gets a precise answer; without one it falls back to a lexical sweep of the whole
workspace, which is the weak signal §4 warns about. Take the channel however they
say it — `#proj-pipeline-audit` or `proj-pipeline-audit`, both normalise to the bare
name. Accept more than one; projects spill across rooms. **Never supply a channel
they did not name**: a channel that does not exist returns nothing and reads as a
quiet fortnight rather than as a bad pattern.

**8. If someone mentioned this in Slack, what words would they use?**
→ `keywords:`. Phrase it exactly like that. Asking "what are the keywords"
invites a tidy taxonomy; asking what words people actually use gets the lexical
reality, which is what Slack search needs (§4: search is lexical). Stems beat
whole words — `deprecat` catches deprecate/deprecated/deprecation.

**9. Is there anything already written down about it?**
→ research targets. A Confluence page, a design doc, a Slack channel. This turns
the research step from a sweep into a lookup, which is cheaper and much less
likely to return the wrong era of the project.

## Follow-ups worth asking

- **"Is any of this already finished?"** The anachronism trap in §7 is a *past*
  version of the same project looking current. If they mention earlier phases,
  note what was in scope then, so the research step can recognise old evidence
  rather than adopt it.
- **"Is this new, or has it been going a while?"** Drives the research window.
  An old project needs the window bounded by what they care about now, not by
  when the first artifact appeared.
- **"Does this one live in Jira at all?"** A project can have zero GitHub trace
  and be fully visible in Jira and Slack, and vice versa (§6). Knowing which
  surfaces are empty stops the research step from reading absence as a problem.

## When they do not know

The answer is **empty**. Write the field empty, say that you did, and say what
it costs: an empty `keywords:` line means Slack chatter about this project will
go to `inbox/` rather than to the project. That is a recoverable, visible gap. A
guessed `keywords:` line is an invisible, unrecoverable one.

The same holds for the whole header. A project may exist on their word alone, with
every pattern empty, recorded as `src: captain` (§10 D3). It is reachable by
name and claims nothing on its own — and `sb-sync` is forbidden from ever
demoting it for lack of evidence.
