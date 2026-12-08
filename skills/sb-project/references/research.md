# Researching the live surfaces, within bounds

Read this before calling anything. The surfaces here are the six in
`docs/design.md` §4, which is authoritative — **if this file and §4 ever
disagree, §4 wins.** This copy exists because a published skill has to be
self-contained (see `skills/README.md`).

Tool names differ between installations: the same Slack or Google Workspace
capability is exposed under different names by different MCP servers. The names
below are examples of what to look for, not an inventory. Find the tool for each
role in your own session's tool list, and never copy a tool name out of another
skill.

## First: check your own reach and say what you found

Authorization is **per-client, not per-environment** (§8.8). Server
*configuration* propagates to a spawned agent; OAuth state does not. So the same
skill reaches six systems for the captain and may reach one for an agent they
spawned, with no error anywhere — the tools are simply not there.

- An absent tool means **"I cannot see it from here,"** never "it does not
  exist." A 401 cannot tell those apart either.
- Report the sources you read *and* the sources you could not reach, and pass
  both to `sb-new-project.sh` (`--sources-consulted`, `--sources-unreachable`)
  so the header records which claim patterns are partial and `sb-sync` can
  revisit them.
- A partial sweep is a legitimate result. An **undeclared** partial sweep is the
  failure.

## The surfaces

Every one of these is **read-only, by decision** (§4). Write tools commonly exist
for Jira, Confluence, Docs and Drive and stay out of bounds: a Jira description
may carry a block another tool parses, and a transition moves work on a board
other people read.

| Role | Access, for example | What to ask it |
|---|---|---|
| Code reviews | `gh` | PRs in the repos they named; keys in their titles |
| Tasks | Atlassian MCP — `searchJiraIssuesUsingJql`, `getJiraIssue` | the epic they named, and its children |
| Wiki | Atlassian MCP — `searchConfluenceUsingCql`, `getConfluencePage` | the page they named |
| Docs / Drive | a Google Workspace MCP — search docs, read a doc, search Drive, read a sheet | the doc they named |
| Calendar | the same server — list events, list calendars | recurring meetings for this project |
| Conversation | a Slack MCP — search, read a channel, read a thread | the channel they named |

Gmail is usually reachable and is **out of scope for v1** (§12): highest volume,
lowest signal density, easiest place to burn the rate-limit budget for nothing.

## The bounds, and why they are not negotiable

§8.5 records the source article's one production incident: a shared storage
integration tripped API rate limits and degraded *other people's* dev
environments. The shared surfaces are often org-wide MCP gateways serving other
engineers, so the shape transfers even though the scale does not.

- **Bounded window on every read. Never a corpus sweep.** Use
  `scripts/sb-window.sh` to compute and print it; it clamps at 90 days and says
  when it clamped.
- **One pass per source per invocation.** If the first pass was not enough, say
  what you would need and let the captain decide — do not loop.
- **Per-source caps.** Tens of items, not hundreds. You are looking for claim
  patterns, not building an archive.
- **A doc-content read returned 3.7–4.2 MB on an ordinary design doc** (§8.5).
  Search for the doc, read the title and the summary, record the URL as `src:`.
  Do not pull the body into context unless the captain asks for something only
  the body answers. The store is a projection, never a replica.

## The traps

**The anachronism trap, which is the important one.** Evidence is dated and
projects are reused. §7's worked example: a sweep for a catalog migration
returns a dedicated Slack channel, three Jira epics and completion kudos —
nearly all January–March 2025, describing an earlier, narrower retirement of a
predecessor service that finished in March 2025. The current 2026 work is
different and broader.

So:

- **Check the date on every piece of evidence before you believe it.** Carry the
  date range of the evidence into whatever you propose: "6 of your last 10 PRs
  in `acme/content` carry `CAT-` keys, all between 2026-08 and 2026-09."
- An artifact describing finished work is evidence about the *past* version of
  the project. Say which era it is from; do not let it set `status:`.
- Completion kudos are the strongest false positive in the set.

**Slack carries two roles at once** (§4) — durable broadcast and ephemeral
chat — so you cannot use the system boundary to tell an announcement worth
filing from chatter. Read the channel, do not scrape it.

**Slack search is lexical** (§4). A search for a concept returns nothing; a
search for the words people type returns the project. This is the reason
question 8 of the interview is phrased the way it is, and the reason a vague
`keywords:` line is worse than an empty one.

**A failing tool is unreachable, not empty.** If the Jira or Confluence tools
error, record that source as unreachable for the run. Do not treat it as the
captain's project being invisible.
