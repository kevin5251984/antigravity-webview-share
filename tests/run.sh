#!/usr/bin/env bash
# Test suite. Runs on macOS and Linux. Never touches the real Antigravity data:
# everything happens in a temporary fake HOME, and app control is disabled.
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
TOOL="$HERE/../antigravity-webview-share"
export ANTIGRAVITY_SKIP_APP_CONTROL=1

PASS=0
FAIL=0
ok() { PASS=$((PASS + 1)); printf 'ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf 'FAIL %s\n' "$1"; }
assert_eq() { if [[ "$2" == "$3" ]]; then ok "$1"; else bad "$1 (expected '$3', got '$2')"; fi; }
assert_true() { local msg="$1"; shift; if "$@"; then ok "$msg"; else bad "$msg"; fi; }
assert_false() { local msg="$1"; shift; if "$@"; then bad "$msg"; else ok "$msg"; fi; }

# ------------------------------------------------------------ hash tests ---
# Expected values computed independently with the JavaScript reference
# implementation (UTF-16 code units, 32-bit arithmetic).
hash_case() {
  local email="$1" expected="$2" got
  got="$("$TOOL" hash "$email")"
  assert_eq "hash '$email'" "$got" "hub-browser-$expected"
}
hash_case 'alice@example.com' 94a4b546
hash_case 'bob@example.com' b61facb9
hash_case 'carol@example.org' 450b4fe8
hash_case 'dave@example.com' 1dd76cfe
hash_case '  ALICE@Example.COM ' 94a4b546
hash_case $'\tBob@Example.com\n' b61facb9

assert_eq "hash prints one line per email" "$("$TOOL" hash alice@example.com bob@example.com | wc -l | tr -d ' ')" 2
assert_false "hash rejects non-email" "$TOOL" hash notanemail
assert_false "hash rejects non-ASCII email" "$TOOL" hash '日本@example.com'

# Cross-check against node, if node is installed.
if command -v node >/dev/null 2>&1; then
  js_hash() {
    node -e '
      const s = process.argv[1].trim().toLowerCase();
      let h = 2166136261;
      for (let i = 0; i < s.length; i++) {
        h ^= s.charCodeAt(i);
        h = h + ((h << 1) + (h << 4) + (h << 7) + (h << 8) + (h << 24));
      }
      console.log((h >>> 0).toString(16).padStart(8, "0"));
    ' "$1"
  }
  for e in 'alice@example.com' 'bob@example.com' '  ALICE@Example.COM ' 'Erin.Smith+tag@example.com' \
           'frank_99@example.net' 'UPPER@EXAMPLE.ORG' 'g@example.com' 'x.y.z@example.io' 'zzz@example.com'; do
    assert_eq "hash matches JS reference for '$e'" "$("$TOOL" hash "$e")" "hub-browser-$(js_hash "$e")"
  done
else
  printf 'skip node cross-check (node not installed)\n'
fi

# ------------------------------------------------------ link/unlink tests ---
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
P="$HOME/Library/Application Support/antigravity/Partitions"
mkdir -p "$P" "$HOME/.gemini"

A="$("$TOOL" hash alice@example.com)"; A="${A#hub-browser-}"
B="$("$TOOL" hash bob@example.com)"; B="${B#hub-browser-}"
C="$("$TOOL" hash carol@example.org)"; C="${C#hub-browser-}"
PA="hub-browser-$A"; PB="hub-browser-$B"; PC="hub-browser-$C"

mkdir -p "$P/$PA/Cookies" "$P/$PB" "$P/hub-browser-anonymous"
echo 'primary-data' > "$P/$PA/marker.txt"
echo 'secondary-data' > "$P/$PB/marker.txt"
echo 'anon' > "$P/hub-browser-anonymous/marker.txt"
mkdir -p "$HOME/outside" && echo keep > "$HOME/outside/keep.txt"
cat > "$HOME/.gemini/google_accounts.json" <<'JSON'
{"active": "alice@example.com", "old": ["Bob@example.com"]}
JSON

# list
out="$("$TOOL" list alice@example.com bob@example.com carol@example.org)"
assert_true "list shows primary folder" grep -q "$PA .*directory" <<<"$out"
assert_true "list maps alice" grep -q "alice@example.com -> $PA (directory)" <<<"$out"
assert_true "list maps carol as missing" grep -q "carol@example.org -> $PC (does not exist)" <<<"$out"
out="$("$TOOL" list)"
assert_true "list reads accounts file best effort" grep -q "bob@example.com -> $PB" <<<"$out"

# dry-run link changes nothing
out="$("$TOOL" link --primary alice@example.com bob@example.com --dry-run)"
assert_true "dry-run link reports planned symlink" grep -q 'dry-run' <<<"$out"
assert_false "dry-run link does not create symlink" test -L "$P/$PB"
assert_true "dry-run link keeps secondary folder" test -f "$P/$PB/marker.txt"
assert_eq "dry-run link creates no backup" "$(ls -d "$HOME"/antigravity-webview-backup-* 2>/dev/null | wc -l | tr -d ' ')" 0

# refusals
assert_false "link refuses missing primary" "$TOOL" link --primary carol@example.org bob@example.com --yes
assert_false "link requires --primary" "$TOOL" link bob@example.com --yes
assert_false "link requires a secondary" "$TOOL" link --primary alice@example.com --yes

# real link
out="$("$TOOL" link --primary alice@example.com bob@example.com --yes --relaunch)" || bad "link exits 0"
assert_true "secondary is now a symlink" test -L "$P/$PB"
assert_eq "symlink points to primary (relative)" "$(readlink "$P/$PB")" "$PA"
assert_eq "secondary sees primary data" "$(cat "$P/$PB/marker.txt")" primary-data
BK="$(ls -d "$HOME"/antigravity-webview-backup-* 2>/dev/null | head -n 1)"
assert_true "backup directory created" test -d "$BK"
assert_eq "secondary original moved to backup" "$(cat "$BK/$PB-original/marker.txt" 2>/dev/null)" secondary-data
assert_eq "secondary copy in backup" "$(cat "$BK/$PB-copy/marker.txt" 2>/dev/null)" secondary-data
assert_eq "primary copy in backup" "$(cat "$BK/$PA-backup/marker.txt" 2>/dev/null)" primary-data
assert_eq "primary folder untouched" "$(cat "$P/$PA/marker.txt")" primary-data
assert_eq "anonymous folder untouched" "$(cat "$P/hub-browser-anonymous/marker.txt")" anon
assert_eq "outside folder untouched" "$(cat "$HOME/outside/keep.txt")" keep

out="$("$TOOL" list)"
assert_true "list shows symlink and target" grep -Eq "$PB +symlink -> $PA" <<<"$out"

# idempotent
out="$("$TOOL" link --primary alice@example.com bob@example.com --yes)"
assert_true "second link is skipped" grep -q 'already linked' <<<"$out"
assert_eq "second link keeps original in backup" "$(cat "$BK/$PB-original/marker.txt")" secondary-data

# primary that is a symlink is refused
assert_false "link refuses primary that is a symlink" "$TOOL" link --primary bob@example.com alice@example.com --yes

# secondary without existing folder (carol) gets a symlink
"$TOOL" link --primary alice@example.com carol@example.org --yes >/dev/null
assert_true "missing secondary folder becomes symlink" test -L "$P/$PC"
assert_eq "carol sees primary data" "$(cat "$P/$PC/marker.txt")" primary-data

# dry-run unlink
"$TOOL" unlink bob@example.com --backup "$BK" --dry-run --yes >/dev/null
assert_true "dry-run unlink keeps symlink" test -L "$P/$PB"

# unlink requires backup
assert_false "unlink requires --backup" "$TOOL" unlink bob@example.com --yes

# unlink bob: restores original
"$TOOL" unlink bob@example.com --backup "$BK" --yes >/dev/null
assert_false "unlink removes symlink" test -L "$P/$PB"
assert_eq "unlink restores secondary original" "$(cat "$P/$PB/marker.txt" 2>/dev/null)" secondary-data
assert_true "unlink keeps symlink in backup" test -L "$BK/$PB-symlink"
assert_eq "primary still intact after unlink" "$(cat "$P/$PA/marker.txt")" primary-data

# unlink carol: no original existed, so folder is simply gone (not deleted data)
"$TOOL" unlink carol@example.org --backup "$BK" --yes >/dev/null
assert_false "unlink carol removes symlink" test -L "$P/$PC"
assert_false "carol has no folder afterwards" test -e "$P/$PC"

# unlink again is a no-op
out="$("$TOOL" unlink bob@example.com --backup "$BK" --yes)"
assert_true "unlink of non-symlink is skipped" grep -q 'skip' <<<"$out"

# link again after unlink works and does not overwrite the old backup original
BK2="$TMP/backup2"
"$TOOL" link --primary alice@example.com bob@example.com --backup "$BK2" --yes >/dev/null
assert_true "relink works" test -L "$P/$PB"
assert_eq "relink moved current secondary to new backup" "$(cat "$BK2/$PB-original/marker.txt")" secondary-data

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
((FAIL == 0))
