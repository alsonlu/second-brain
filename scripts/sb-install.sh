#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: sb-install.sh [--dry-run] [--uninstall] [--workspace PATH]

Sets up second-brain for the current user, from wherever this repo is cloned:
  - links each skills/sb-* directory into ~/.claude/skills/
  - adds the loader to the SessionStart hooks in ~/.claude/settings.json
  - creates the empty store with scripts/sb-init-workspace.sh

Running it again changes nothing. It installs nothing else.

  --dry-run         print what would change, and change nothing
  --uninstall       remove the skill links and the hook; the store is left alone
  --workspace PATH  the store (default: $SB_WORKSPACE, else
                    ~/Documents/workspace/second-brain)

Needs jq to edit settings.json. Before rewriting settings.json it copies the
previous version to settings.json.sb-install.bak.

Exit: 0 done or nothing to do, 2 refused (nothing changed), 1 usage error.
EOF
}

DRY=0
MODE=install
WORKSPACE="${SB_WORKSPACE:-$HOME/Documents/workspace/second-brain}"
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY=1 ;;
    --uninstall) MODE=uninstall ;;
    --workspace)
      [ $# -ge 2 ] || { usage >&2; exit 1; }
      WORKSPACE="$2"; shift ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'unknown argument: %s\n\n' "$1" >&2; usage >&2; exit 1 ;;
  esac
  shift
done
case "$WORKSPACE" in
  /*) ;;
  *) WORKSPACE="$PWD/$WORKSPACE" ;;
esac

REPO="$(cd "$(dirname "$0")/.." && pwd -P)"
INIT="$REPO/scripts/sb-init-workspace.sh"
LOADER="$REPO/scripts/sb-load-context.sh"
SKILLS_DIR="$HOME/.claude/skills"
SETTINGS="$HOME/.claude/settings.json"
STORE_MARKER=".sb-workspace"

shell_quote() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }
LOADER_CMD="$(shell_quote "$LOADER")"
HOOK_CMD="$LOADER_CMD $(shell_quote "$WORKSPACE")"

changes=0
refusals=""

report() { printf '%-9s %s\n' "$1:" "$2"; }
change() {
  if [ "$DRY" -eq 1 ]; then report "would $1" "$3"; else report "$2" "$3"; fi
  changes=$((changes + 1))
}
refuse() { refusals="${refusals}refused:  $1"$'\n'; }
stop_if_refused() {
  [ -z "$refusals" ] && return 0
  printf '%s' "$refusals" >&2
  printf 'Nothing was changed.\n' >&2
  exit 2
}

skill_names() {
  local d
  for d in "$REPO"/skills/sb-*/; do
    [ -f "$d/SKILL.md" ] && basename "$d"
  done
}

link_state() {
  local dest="$SKILLS_DIR/$1" target="$REPO/skills/$1"
  if [ -L "$dest" ]; then
    if [ "$(readlink "$dest")" = "$target" ]; then echo ours; else echo foreign; fi
  elif [ -e "$dest" ]; then
    echo foreign
  else
    echo absent
  fi
}

settings_json() {
  if [ -s "$SETTINGS" ]; then cat "$SETTINGS"; else printf '{}\n'; fi
}

hook_commands() {
  settings_json | jq -r '.hooks.SessionStart[]?.hooks[]?.command? // empty'
}

write_settings() {
  mkdir -p "$(dirname "$SETTINGS")"
  [ ! -e "$SETTINGS" ] || cp -p "$SETTINGS" "$SETTINGS.sb-install.bak"
  printf '%s\n' "$1" > "$SETTINGS"
}

preflight() {
  if ! command -v jq >/dev/null 2>&1; then
    refuse "jq is required to edit $SETTINGS and is not on PATH. Install jq, or add the hook by hand (docs/design.md, \"Registering the loader\")."
    stop_if_refused
  fi
  if ! settings_json | jq -e 'type == "object" and ((.hooks // {}) | type == "object") and ((.hooks.SessionStart // []) | type == "array")' >/dev/null 2>&1; then
    refuse "$SETTINGS is not a JSON object with an array at .hooks.SessionStart. Fix it first."
    stop_if_refused
  fi
}

preflight_install() {
  local name cmd
  for name in $(skill_names); do
    if [ "$(link_state "$name")" = foreign ]; then
      refuse "$SKILLS_DIR/$name already exists and is not a link to $REPO/skills/$name. Move it aside and re-run."
    fi
  done
  while IFS= read -r cmd; do
    case "$cmd" in
      "$HOOK_CMD") ;;
      *sb-load-context.sh*)
        refuse "$SETTINGS already runs a second-brain loader that is not this one: $cmd. Run sb-install.sh --uninstall from the clone that added it, or remove that SessionStart entry by hand, then re-run." ;;
    esac
  done < <(hook_commands)
  if [ -e "$WORKSPACE" ] && [ ! -d "$WORKSPACE" ]; then
    refuse "$WORKSPACE exists and is not a directory."
  fi
  stop_if_refused
}

install_store() {
  local out
  if [ "$DRY" -eq 1 ]; then
    if [ -f "$WORKSPACE/$STORE_MARKER" ]; then
      report exists "store at $WORKSPACE"
    else
      change create created "store at $WORKSPACE (scripts/sb-init-workspace.sh)"
    fi
    return 0
  fi
  if ! out=$("$INIT" "$WORKSPACE" 2>&1); then
    printf '%s\n' "$out" >&2
    printf 'Nothing else was changed.\n' >&2
    exit 2
  fi
  case "$out" in
    *created:*) change create created "store at $WORKSPACE" ;;
    *) report exists "store at $WORKSPACE" ;;
  esac
}

install_links() {
  local name
  for name in $(skill_names); do
    case "$(link_state "$name")" in
      ours) report exists "$SKILLS_DIR/$name" ;;
      absent)
        if [ "$DRY" -eq 0 ]; then
          mkdir -p "$SKILLS_DIR"
          ln -s "$REPO/skills/$name" "$SKILLS_DIR/$name"
        fi
        change link linked "$SKILLS_DIR/$name -> $REPO/skills/$name" ;;
    esac
  done
}

install_hook() {
  if hook_commands | grep -Fqx -- "$HOOK_CMD"; then
    report exists "SessionStart hook in $SETTINGS"
    return 0
  fi
  if [ "$DRY" -eq 0 ]; then
    write_settings "$(settings_json | jq --arg cmd "$HOOK_CMD" \
      '.hooks.SessionStart = ((.hooks.SessionStart // []) + [{matcher: "", hooks: [{type: "command", command: $cmd, timeout: 10}]}])')"
  fi
  change add added "SessionStart hook in $SETTINGS: $HOOK_CMD"
}

uninstall_links() {
  local name
  for name in $(skill_names); do
    case "$(link_state "$name")" in
      ours)
        [ "$DRY" -eq 1 ] || rm "$SKILLS_DIR/$name"
        change remove removed "$SKILLS_DIR/$name" ;;
      foreign) report left "$SKILLS_DIR/$name (not a link into this clone)" ;;
    esac
  done
}

uninstall_hook() {
  local cmd found=0
  while IFS= read -r cmd; do
    case "$cmd" in "$LOADER_CMD"*|"$LOADER"|"$LOADER "*) found=1 ;; esac
  done < <(hook_commands)
  [ "$found" -eq 1 ] || return 0
  if [ "$DRY" -eq 0 ]; then
    write_settings "$(settings_json | jq --arg pre "$LOADER_CMD" --arg raw "$LOADER" '
      def ours: (.command? // "") as $c | ($c | startswith($pre)) or $c == $raw or ($c | startswith($raw + " "));
      .hooks.SessionStart |= [ .[]
        | if ((.hooks? // []) | any(ours))
          then (.hooks |= map(select(ours | not))) | select(.hooks | length > 0)
          else . end ]
      | if .hooks.SessionStart == [] then del(.hooks.SessionStart) else . end
      | if .hooks == {} then del(.hooks) else . end')"
  fi
  change remove removed "SessionStart hook for $LOADER from $SETTINGS"
}

preflight
if [ "$MODE" = install ]; then
  preflight_install
  install_store
  install_links
  install_hook
else
  uninstall_links
  uninstall_hook
  report left "store at $WORKSPACE (it is yours; nothing here deletes it)"
fi

printf '\n'
if [ "$DRY" -eq 1 ]; then
  printf 'dry run: %d change(s) would be made, nothing was changed\n' "$changes"
elif [ "$changes" -eq 0 ]; then
  printf 'nothing to do — already %s\n' "$([ "$MODE" = install ] && echo installed || echo uninstalled)"
elif [ "$MODE" = install ]; then
  printf 'install: %d change(s). Start a new Claude Code session to load the root context.\n' "$changes"
else
  printf 'uninstall: %d change(s). New sessions no longer load the root context.\n' "$changes"
fi
