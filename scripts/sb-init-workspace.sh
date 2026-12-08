#!/usr/bin/env bash
#
# sb-init-workspace.sh — create the PARA workspace the second brain operates on.
#
# The CAPTAIN runs this, not an agent and not firstmate. It creates the five PARA
# directories, git-inits the workspace, and writes a root CLAUDE.md template
# carrying its own as-of: stamp, the active-portfolio section, and a compact
# fact-routing summary so every session sees which store owns which kind of fact.
# The template is kept well under the loader's 60-line budget so 10 project lines
# plus the captain's own prose still fit; its test asserts that headroom.
#
# Usage:  sb-init-workspace.sh [target-path]
#         default target: ~/Documents/workspace/second-brain
#
# Idempotent: re-running creates only what is missing and never rewrites an
# existing CLAUDE.md. Refuses rather than clobbers a non-empty target it did not
# create. Prints exactly what it created.
#
# Exit: 0 created or already current, 2 refused, 1 usage error.

set -euo pipefail

TARGET="${1:-$HOME/Documents/workspace/second-brain}"
MARKER=".sb-workspace"
PARA_DIRS="inbox projects areas resources archives"
AS_OF="$(date +%Y-%m-%d)"
created=0

say_created() { printf 'created: %s\n' "$1"; created=$((created + 1)); }
say_exists()  { printf 'exists:  %s\n' "$1"; }
refuse()      { printf 'refused: %s\n' "$1" >&2; exit 2; }

if [ -e "$TARGET" ] && [ ! -d "$TARGET" ]; then
  refuse "$TARGET exists and is not a directory"
fi

# A target without our marker is someone else's directory. Nothing in it is ours
# to overwrite, so refuse and say why. Entries that cannot be clobbered (an empty
# git repo, OS noise) do not count as occupied.
if [ -d "$TARGET" ] && [ ! -f "$TARGET/$MARKER" ]; then
  for entry in "$TARGET"/* "$TARGET"/.[!.]* "$TARGET"/..?*; do
    [ -e "$entry" ] || continue
    case "${entry##*/}" in
      .git|.DS_Store) continue ;;
      *) refuse "$TARGET is not empty and was not created by this script (found ${entry##*/}). Move it aside or pass a different path." ;;
    esac
  done
fi

if [ -d "$TARGET" ]; then
  say_exists "$TARGET/"
else
  mkdir -p "$TARGET"
  say_created "$TARGET/"
fi

for d in $PARA_DIRS; do
  if [ -d "$TARGET/$d" ]; then
    say_exists "$d/"
  else
    mkdir -p "$TARGET/$d"
    say_created "$d/"
  fi
  # git will not carry an empty directory; a placeholder keeps the tree intact.
  if [ -e "$TARGET/$d/.gitkeep" ]; then
    say_exists "$d/.gitkeep"
  else
    : > "$TARGET/$d/.gitkeep"
    say_created "$d/.gitkeep"
  fi
done

if [ -d "$TARGET/.git" ]; then
  say_exists ".git/"
else
  git init -q -b main "$TARGET" 2>/dev/null || git init -q "$TARGET"
  say_created ".git/ (git repo, no remote — this store is local by decision)"
fi

if [ -f "$TARGET/CLAUDE.md" ]; then
  say_exists "CLAUDE.md (left untouched)"
else
  {
    printf '# Second brain — root context\n'
    printf '\n'
    printf 'as-of: %s\n' "$AS_OF"
    cat <<'SB_ROOT_TEMPLATE'
budget: 60 lines, at most 10 active projects resident here

This file is the only part of the workspace loaded on every session. Keep it
inside the budget. If anything below is more than two weeks past its `as-of:`
stamp, treat it as suspect and say so out loud rather than planning against it.

## Active portfolio

At most 10. One line each: `slug — goal (as-of: YYYY-MM-DD, src: ...)`.
Detail lives in `projects/<slug>/CLAUDE.md` and is read only when needed.

- _none yet — run `sb-project` to open one, or add a line by hand._

## Where each kind of fact lives

One fact, one home — the same fact in two stores rots at two rates. **What is
currently true about my work** lives here; agent behaviour and preferences in
firstmate `data/captain.md`, fleet gotchas in `data/learnings.md`, a repo's own
code facts in that repo's `AGENTS.md`, task-scoped findings in that task's item.
Full table: second-brain `docs/design.md` §9.

## This workspace

```
inbox/      captures nothing confidently claimed — refusing to route is on purpose
projects/   active work with an end state; each has its own CLAUDE.md
areas/      standing responsibilities, no end state
resources/  reference material
archives/   retired items from the other three
```

## Provenance

Every fact carries `src:` and `as-of:`. `src: captain` is legitimate on my word
alone and must never be demoted for lack of evidence. Agent inference is
labelled as inference and is never promoted to fact by a later pass.
SB_ROOT_TEMPLATE
  } > "$TARGET/CLAUDE.md"
  say_created "CLAUDE.md (as-of: $AS_OF)"
fi

if [ -f "$TARGET/$MARKER" ]; then
  say_exists "$MARKER"
else
  printf 'sb-workspace: v1\ncreated: %s\n' "$AS_OF" > "$TARGET/$MARKER"
  say_created "$MARKER"
fi

printf '\n%s at %s\n' "$([ "$created" -gt 0 ] && echo "workspace ready" || echo "nothing to do — workspace already current")" "$TARGET"
printf 'Next: commit it yourself. scripts/sb-install.sh registers the loader (docs/design.md, "Registering the loader").\n'
