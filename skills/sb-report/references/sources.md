# The surfaces a report reads, and what to ask each one

The surfaces here are the six in `docs/design.md` §4, which is authoritative —
**if this file and §4 ever disagree, §4 wins.** This copy exists because a
published skill has to be self-contained (see `skills/README.md`).

Tool names differ between installations: the same Slack or Google Workspace
capability is exposed under different names by different MCP servers. The names
below are examples of what to look for, not an inventory. Find the tool for each
role in your own session's tool list, and never copy a tool name out of another
skill.

## Check your reach first

Authorization is **per-client, not per-environment** (§8.8). Server
configuration propagates to a spawned agent; OAuth state does not. The same
skill reaches six systems for the captain and may reach one for an agent they
spawned, and nothing errors — the tools are simply absent.

So before reporting: note which of these you can actually see, and name the gap
in the report. **An absent tool means "I cannot see it from here," never "it
does not exist"** — a distinction a 401 cannot make either. A report that
silently covers two surfaces instead of six is the §8.8 failure wearing the
shape of a complete answer.

## What to ask each surface

| Surface | Tools, for example | What a report asks it | Cap |
|---|---|---|---|
| GitHub | `gh` | `pr_search=` from the plan: PRs in the claimed repos, updated inside the window; where the plan gives `pr_path_filter=`, drop PRs whose `gh pr view <n> --json files` has nothing under those paths | tens of PRs, newest first |
| Jira | Atlassian MCP — `searchJiraIssuesUsingJql`, `getJiraIssue` | `jql=` from the plan, then one `getJiraIssue` per distinct key found in PR titles | one JQL pass; one fetch per key, deduplicated |
| Slack | a Slack MCP — search, read a channel, read a thread | whichever question the plan's `slack_scope` names — a `slack_query=in:#<channel>` per declared channel, or the `slack_terms=` fallback, never both — then read only the threads that look like decisions | one search per channel, or one term search; a handful of threads |
| Confluence | Atlassian MCP — `searchConfluenceUsingCql`, `getConfluencePage` | only a page the project names — never a CQL sweep | one page |
| Docs / Drive | a Google Workspace MCP — search docs, search Drive, read a doc | titles and links. **A doc-content read returned 3.7–4.2 MB on an ordinary design doc** (§8.5) — do not pull a body in for a report | search only |
| Calendar | the same server — list events, list calendars | what meetings happened in the window, when the captain asks | one pass |

Gmail is usually reachable and is **out of scope for v1** (§12).

Everything here is **read-only, by decision** (§4). A report never writes
anywhere — not a Jira comment, not a Confluence page, not the store.

## Bounds, and why

§8.5: the source article's one production incident was a shared integration
tripping API rate limits and degrading *other people's* dev environments. The
shared surfaces are often org-wide MCP gateways serving other engineers, so the
shape transfers.

- Bounded window on every read. Use `../../scripts/sb-window.sh`; it clamps at
  90 days and says when it clamped.
- One pass per source per invocation. If one pass was not enough, say what is
  missing rather than looping.
- Per-source caps, newest first.

## Turning PRs into work

`[A-Z]+-[0-9]+` is the key pattern (§5). `../../scripts/sb-keys.sh extract`
applies it; `--lax` additionally accepts the lowercase keys branch names carry.

Two honesty rules:

- **Extraction is pattern-only, with no denylist.** `UTF-8` and `COVID-19` match
  the shape of a key and cannot be told from a real one without knowing the
  installation's project keys. That is deliberate: every extracted key is
  resolved against Jira, so a lookalike shows up as *unresolved* rather than as
  a quiet wrong answer. Report unresolved keys as unresolved.
- **A PR with no key is still work.** §6 measured a key in 25 of 30 recent PR
  titles in the installation this was designed against, so roughly 17% carried
  none. Those are invisible to tier 1 routing, and telling the captain which of
  their work is invisible is useful.

## Two traps

**Slack carries two roles at once** (§4) — durable broadcast and ephemeral chat
on one surface — so you cannot use the system boundary to tell an announcement
worth reporting from chatter.

**Slack search is lexical** (§4). Searching for a concept returns nothing. This
is why a report that finds nothing for a project is evidence about its
`keywords:` line at least as often as it is evidence about the week, and why
saying which terms you searched matters more than it looks.

A declared `slack:` channel is the one way out of that: `in:#<channel>` is a
scope rather than a lexical guess, so an empty result from it really is evidence
about the week. The two cases therefore get reported differently — the plan's
`slack_scope` and `slack_precision` lines tell you which one you are in, and a
project with no channel is listed in `no-claim-pattern-for` even when a term
fallback ran, because the fallback answers a vaguer question.

## A failing tool is unreachable, not empty

If the Jira or Confluence tools error, report that source as unreachable for the
run. Do not report the captain's Jira work as absent.
