#!/usr/bin/env bash
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$HERE/lib.sh"
REPO="$(cd "$HERE/../.." && pwd)"

setup_tmp
printf 'test: publishable tree\n'

rot13() { tr 'A-Za-z' 'N-ZA-Mn-za-m'; }

ROT13_PATHS='/hfref/
qbphzragf/jbexfcnpr/svefgzngr'

ROT13_WORDS='crybgba
barcrybgba
crybgbaplpyr
angbzn
dhneel-zpc
fqz.argjbex
gerrubhfr
pzf-pngnybt
pbfzbf
ohernh
gnetrg-zrgevpf
qngncher
cbqvhz
fjrrcre
pbzzreprgbbyf
xebabf
fxvyyuho
fubc-cyngsbez
rpbzz
zntvpung
jneenagl-cyngsbez
cnlzragf-cyngsbez
rg-freivprf
qrpx-cyngsbez
fho-4134
pbagrkg-qbp-hcqngre
qnvyl-fgnaqhc-cbfgre'

ROT13_OWNER='nyfba
nyfbayh'

printf '%s\n' "$ROT13_PATHS" | rot13 > "$TMPROOT/paths"
printf '%s\n' "$ROT13_WORDS" | rot13 > "$TMPROOT/words"
printf '%s\n' "$ROT13_OWNER" | rot13 > "$TMPROOT/owner"

if git -C "$REPO" rev-parse --git-dir >/dev/null 2>&1; then
  (cd "$REPO" && git ls-files -co --exclude-standard) > "$TMPROOT/files"
else
  (cd "$REPO" && find . -type f ! -path './.git/*' | sed 's|^\./||') > "$TMPROOT/files"
fi
note "scanning $(wc -l < "$TMPROOT/files" | tr -d ' ') files"

scan() {
  local flags="$1" list="$2"
  ( cd "$REPO" && while IFS= read -r f; do
      [ -f "$f" ] || continue
      grep -n -i -F $flags -f "$list" -- "$f" 2>/dev/null | sed "s|^|$f:|"
    done < "$TMPROOT/files" )
}

hits=$(scan "" "$TMPROOT/paths")
assert_eq "" "$hits" "no file contains a home-directory path"

hits=$(scan "-w" "$TMPROOT/words")
assert_eq "" "$hits" "no file names an employer, an internal host or repo, or a personal project"

grep -v -x 'LICENSE' "$TMPROOT/files" > "$TMPROOT/files-but-license"
hits=$( cd "$REPO" && while IFS= read -r f; do
    [ -f "$f" ] || continue
    grep -n -i -F -w -f "$TMPROOT/owner" -- "$f" 2>/dev/null | sed "s|^|$f:|"
  done < "$TMPROOT/files-but-license" )
assert_eq "" "$hits" "the owner's name appears only in LICENSE"
if grep -q -i -F -f "$TMPROOT/owner" "$REPO/LICENSE" 2>/dev/null; then
  pass "LICENSE names the copyright holder"
else
  failed "LICENSE names the copyright holder" "LICENSE is missing or does not name the owner"
fi
assert_contains "MIT License" "$(cat "$REPO/LICENSE" 2>/dev/null)" "LICENSE is MIT"

printf 'see %ssomeone/x\n' "$(printf '/HFREF/' | rot13)" > "$TMPROOT/probe.txt"
if grep -q -i -F -f "$TMPROOT/paths" "$TMPROOT/probe.txt"; then
  pass "the path check catches a planted home-directory path"
else
  failed "the path check catches a planted home-directory path" "decoded list: $(tr '\n' ' ' < "$TMPROOT/paths")"
fi

summary "publishable tree"
