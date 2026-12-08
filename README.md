# second-brain

second-brain gives a Claude Code agent a small, dated, local notebook of what is
true about your work right now. The agent reads its root page at the start of
every session, in every repository, so sessions stop starting cold.

The notebook is a PARA workspace of plain markdown in its own local git repo. Six
skills keep it current and read it back:

- `sb-capture` files one fact, decision, or link into the project that claims it.
- `sb-project` opens a project and writes the claim patterns that route work to it.
- `sb-report` reports what happened over a period, by project, and writes nothing.
- `sb-sync` re-checks the store against its sources and flags drift instead of correcting it.
- `sb-meeting-notes` ingests meeting transcripts, one meeting occurrence at a time.
- `sb-bootstrap` derives a first portfolio by interview, then checks it against your sources.

This repository holds the skills and their scripts only. Your workspace, which this
README calls the store, lives in a separate directory and never enters this repo.
The design, and the reasoning behind each rule, is in
[`docs/design.md`](docs/design.md).

## Requirements

- Claude Code.
- `bash`, `git`, and `jq`. Recent macOS versions ship `jq` at `/usr/bin/jq`. Elsewhere,
  install it with your package manager.
- Optional, for the skills that read sources: tools for GitHub (`gh`), Jira and
  Confluence, Slack, and Google Workspace in your Claude Code session. Each skill
  checks which of these it can reach and says which ones it could not.

## Set up

Clone the repository where you want it to live, then run the installer from the
clone:

```bash
git clone <this repository> ~/src/second-brain
~/src/second-brain/scripts/sb-install.sh
```

Start a new Claude Code session. The first lines of the session context start with
`[second-brain]` and show the empty root page.

To see what the installer would change before it changes anything, run it with
`--dry-run`. To keep the store somewhere other than the default, pass
`--workspace PATH`. Running the installer again changes nothing.

## What the installer touches

The installer changes three things, and nothing else:

1. It links each `skills/sb-*` directory into `~/.claude/skills/`.
2. It adds one `SessionStart` hook to `~/.claude/settings.json`. The hook runs
   `scripts/sb-load-context.sh` from your clone, with the store path as its argument.
   Before it rewrites `settings.json`, it copies the old file to
   `settings.json.sb-install.bak`.
3. It runs `scripts/sb-init-workspace.sh` to create the empty store at
   `~/Documents/workspace/second-brain`. The store has the five PARA directories, a
   root `CLAUDE.md` with an empty portfolio, and its own git repo with no remote.

The installer refuses, and changes nothing, when any of these is true:

- A file or directory that it did not make is in the way.
- `settings.json` is not valid JSON.
- Another clone's loader is already registered.

It installs no other tool, and it schedules nothing. The only code that runs
without you asking is the loader. The loader reads one local file, makes no network
call, and finishes in well under a second.

## Remove it

```bash
~/src/second-brain/scripts/sb-install.sh --uninstall
```

The uninstaller removes the skill links that point into this clone and the hook
entry for this clone's loader. It keeps your other hooks and settings. It does not
delete the store, because the store is your data. Delete that directory yourself
if you no longer want it. Add `--dry-run` to see what the uninstaller would remove.

## First steps

1. Run `/sb-project` for each piece of work you want the agent to know about.
   Run `/sb-bootstrap` instead to set up several projects in one session.
2. Run `/sb-capture` whenever you want something remembered.
3. After two weeks, run `/sb-report`. It writes nothing, so it is the safe way to
   find out whether your claim patterns route the right work to each project.
4. Run `/sb-sync` when the loader reports that the root page is stale.

Commit the store yourself after changes. `sb-sync` commits only when it changed
something.

## Use with firstmate

The skills work in plain Claude Code. The firstmate fork adds one optional piece,
which lives in the firstmate repository, not here: a daily `sb-daily-sync` check.
After 08:00 local time, once a day, the check reminds firstmate to run `/sb-sync`
across your projects. It is configured in firstmate, and nothing in this
repository schedules anything.

## Repository layout

```
skills/<name>/   one directory per skill: SKILL.md, references/, scripts/
scripts/         shared helpers, the installer, and their tests in scripts/tests/
docs/            design.md (the design of record) and follow-ups.md (open questions)
```

## Tests

```bash
scripts/tests/run-tests.sh
```

The tests take no arguments, make no network calls, and keep every fixture under
`$TMPDIR`. The installer test runs the installer twice in a throwaway `HOME` and
checks that the second run changes nothing.

## License

MIT. See [`LICENSE`](LICENSE).
