#!/usr/bin/env bash
# Self-check: builds a throwaway profile in a temp root with a stub `claude`.
# Touches nothing real. Exits non-zero on the first failure.
set -euo pipefail
cd "$(dirname "$0")"

CC_BIN="${CC_BIN:-./bin/cc-profile}"

TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin"
# Exported once so no call below can touch the real ~/.local/bin or profiles.
export CC_PROFILE_BIN_DIR="$TMP/launchers"
export CC_PROFILE_ROOT="$TMP/root"
# A fixture home, so results don't depend on this machine's ~/.claude.
export HOME="$TMP/home"
mkdir -p "$HOME/.claude"/{skills,agents,commands,plugins/cache,projects,sessions}
printf '{}\n' > "$HOME/.claude/settings.json"
: > "$HOME/.claude/history.jsonl"; : > "$HOME/.claude/.credentials.json"
printf '{"mcpServers": {"m": {}}, "oauthAccount": {"id": "x"}}\n' > "$HOME/.claude.json"
unset CC_PROFILE_SRC CC_CLAUDE_ARGS CC_CLAUDE_BIN ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN
cat > "$TMP/bin/claude" <<'STUB'
#!/bin/sh
echo "$CLAUDE_CONFIG_DIR"
for a in "$@"; do echo "arg:$a"; done
[ -z "${ANTHROPIC_API_KEY:-}${ANTHROPIC_AUTH_TOKEN:-}" ] || echo "inherited-key"
STUB
chmod +x "$TMP/bin/claude"
export PATH="$TMP/launchers:$TMP/bin:$PATH"

DIR="$TMP/root/t1"
out=$($CC_BIN t1)

fail() { echo "FAIL: $1" >&2; exit 1; }

[ "$out" = "$DIR" ] || fail "claude ran with CLAUDE_CONFIG_DIR=$out, expected $DIR"

# shared entries are symlinks that resolve
for n in skills agents commands plugins settings.json; do
  [ -L "$DIR/$n" ] || fail "$n is not a symlink"
  [ -e "$DIR/$n" ] || fail "$n symlink is broken"
done
[ -e "$DIR/skills" ] || fail "no skills linked at all"

# plugins are shared whole, so installed plugin code is reachable
[ -d "$DIR/plugins/cache" ] || fail "plugin cache not reachable through the profile"

# identity and per-profile state must NOT be shared
for n in projects sessions history.jsonl .credentials.json; do
  [ -e "$DIR/$n" ] && fail "$n should not exist in a fresh profile"
done

# a real directory the profile already owns must not get a link nested inside it
mkdir -p "$DIR/skills"/.keep 2>/dev/null || true
rm -f "$DIR/skills" 2>/dev/null || true
mkdir -p "$DIR/skills"
$CC_BIN t1 >/dev/null 2>&1
[ -L "$DIR/skills" ] && fail "clobbered a real skills dir"
[ -e "$DIR/skills/skills" ] && fail "nested a link inside a real skills dir"
rmdir "$DIR/skills"

# seeded config has MCP servers and no account
python3 - "$DIR/.claude.json" <<'PY' || exit 1
import json, sys
d = json.load(open(sys.argv[1]))
assert "mcpServers" in d, "mcpServers missing from seeded .claude.json"
assert "oauthAccount" not in d, "oauthAccount leaked into seeded .claude.json"
PY

# second run is idempotent
$CC_BIN t1 >/dev/null

# bad usage is rejected
if $CC_BIN 2>/dev/null; then
  fail "missing profile name should exit non-zero"
fi

for n in ../x .hidden a/b "a b" add delete; do
  if $CC_BIN add "$n" </dev/null >/dev/null 2>&1; then fail "accepted profile name '$n'"; fi
done

# --- launcher ---
L="$TMP/launchers"
[ -x "$L/cc_t1" ] || fail "first run did not create cc_t1"
out=$(cd / && cc_t1 -p "two words")
[ "$out" = "$DIR
arg:-p
arg:two words" ] || fail "launcher output: $out"

# --- custom endpoint ---
KEY='s3"cr\et '"'"'$x'
out=$(printf '%s\n' "$KEY" | $CC_BIN add gw --base-url https://gw.example/v1 --key-stdin \
  --model big --small-model tiny 2>&1)
case "$out" in *s3*) fail "key printed by add";; esac
E="$TMP/root/gw/endpoint.json"
KEY="$KEY" python3 - "$E" <<'PY' || fail "endpoint.json is wrong"
import json, os, stat, sys
assert stat.S_IMODE(os.stat(sys.argv[1]).st_mode) == 0o600
assert json.load(open(sys.argv[1])) == {"env": {
    "ANTHROPIC_BASE_URL": "https://gw.example/v1",
    "ANTHROPIC_API_KEY": os.environ["KEY"],
    "ANTHROPIC_MODEL": "big",
    "ANTHROPIC_DEFAULT_OPUS_MODEL": "big",
    "ANTHROPIC_DEFAULT_SONNET_MODEL": "big",
    "ANTHROPIC_DEFAULT_HAIKU_MODEL": "tiny",
}}
PY
out=$(ANTHROPIC_API_KEY=other ANTHROPIC_AUTH_TOKEN=other cc_gw hi)
[ "$out" = "$TMP/root/gw
arg:--settings
arg:$E
arg:hi" ] || fail "endpoint run: $out"
if cc_gw --settings x >/dev/null 2>&1; then fail "--settings allowed on an endpoint profile"; fi

# re-adding rotates the key; re-adding without a URL keeps the endpoint
printf 'new' | $CC_BIN add gw --base-url https://gw.example --key-stdin >/dev/null
grep -q '"ANTHROPIC_API_KEY": "new"' "$E" || fail "key not rotated"
grep -q AUTH_TOKEN "$E" && fail "token var present"
$CC_BIN add gw </dev/null >/dev/null
grep -q '"new"' "$E" || fail "endpoint lost on plain re-add"

# a second custom profile is independent of the first
printf 'other' | $CC_BIN add other-gw --base-url https://other.example --key-stdin --model om >/dev/null
grep -q '"ANTHROPIC_API_KEY": "other"' "$TMP/root/other-gw/endpoint.json" || fail "second custom profile missing its key"
grep -q '"ANTHROPIC_API_KEY": "new"' "$E" || fail "second add overwrote first profile's key"
printf 'other2' | $CC_BIN edit other-gw --key-stdin >/dev/null
grep -q '"other2"' "$TMP/root/other-gw/endpoint.json" || fail "edit of second profile did not rotate its key"
grep -q '"ANTHROPIC_API_KEY": "new"' "$E" || fail "edit of second profile touched the first"
$CC_BIN delete other-gw -y >/dev/null

# interactive add: choosing "custom endpoint" asks for and saves every field.
# Answers are sent only once their prompt appears, over a real terminal.
cat > "$TMP/tty_add.py" <<'PY'
import os, pty, select, sys
name, steps = sys.argv[1], [a.split("=", 1) for a in sys.argv[2:]]
pid, fd = pty.fork()
if pid == 0:
    os.execvp("bash", ["bash", "-c", os.environ["CC_BIN"] + ' add "$1"', "bash", name])
buf = b""
while True:
    if not select.select([fd], [], [], 10)[0]:
        os.kill(pid, 9); sys.exit("timed out: %r" % buf)
    try: chunk = os.read(fd, 1024)
    except OSError: break
    if not chunk: break
    buf += chunk
    if steps and steps[0][0].encode() in buf:
        os.write(fd, steps.pop(0)[1].encode() + b"\n"); buf = b""
status = os.waitpid(pid, 0)[1]
sys.exit("unasked: %r" % steps if steps else int(status != 0))
PY
CC_BIN="$CC_BIN" python3 "$TMP/tty_add.py" tty-gw "Type:=2" "Base URL:=https://tty.example" \
  "API key=ttykey" "Main model=mm" "Small/fast model=sm" || fail "interactive custom add failed"
python3 - "$TMP/root/tty-gw/endpoint.json" <<'PY' || fail "interactive endpoint.json is wrong"
import json, sys
e = json.load(open(sys.argv[1]))["env"]
assert (e["ANTHROPIC_BASE_URL"], e["ANTHROPIC_API_KEY"]) == ("https://tty.example", "ttykey")
assert (e["ANTHROPIC_MODEL"], e["ANTHROPIC_DEFAULT_HAIKU_MODEL"]) == ("mm", "sm")
PY
if CC_BIN="$CC_BIN" python3 "$TMP/tty_add.py" tty-bad "Type:=2" "Base URL:=" 2>/dev/null; then fail "empty base URL accepted"; fi
[ ! -e "$TMP/root/tty-bad" ] || fail "failed interactive add created a profile"
$CC_BIN delete tty-gw -y >/dev/null

# bad add usage creates nothing
bad() { if printf 'k' | $CC_BIN add bad "$@" >/dev/null 2>&1; then fail "add accepted: $*"; fi; }
bad --base-url https://x
bad --base-url ftp://x --key-stdin
bad --key-stdin
bad --model m
bad --base-url https://x --key-stdin --key-stdin
if $CC_BIN add bad --base-url https://x --key-stdin </dev/null >/dev/null 2>&1; then fail "empty key accepted"; fi
[ -e "$TMP/root/bad" ] && fail "failed add left a profile behind"

# --- delete ---
if $CC_BIN delete gw </dev/null >/dev/null 2>&1; then fail "deleted without confirmation"; fi
[ -f "$E" ] || fail "refused delete still removed files"
$CC_BIN delete gw -y >/dev/null
[ -e "$TMP/root/gw" ] && fail "profile folder survived delete"
[ -e "$L/cc_gw" ] && fail "launcher survived delete"
if $CC_BIN delete gw -y >/dev/null 2>&1; then fail "deleting an unknown profile should fail"; fi

# shared files and unrelated executables survive
mkdir -p "$TMP/src/skills"; echo keep > "$TMP/src/skills/s"
echo mine > "$L/cc_x"
CC_PROFILE_SRC="$TMP/src" $CC_BIN add x </dev/null >/dev/null 2>&1
[ -L "$TMP/root/x/skills" ] || fail "test profile did not link skills"
$CC_BIN delete x -y >/dev/null 2>&1
[ "$(cat "$TMP/src/skills/s")" = keep ] || fail "delete followed a symlink into the shared config"
[ "$(cat "$L/cc_x")" = mine ] || fail "touched an executable we don't own"

# --- install.sh, piped as in the README, from a local file:// copy ---
I="$TMP/install"; mkdir -p "$I"
# HOME is the fixture, so the alias-writing install never touches real shell profiles.
mkdir -p "$HOME/.config/fish"
printf 'alias aic=custom\n' > "$HOME/.bashrc"   # pre-existing alias: must be updated in place
: > "$HOME/.zshrc"; : > "$HOME/.profile"; : > "$HOME/.config/fish/config.fish"
inst() { CC_PROFILE_BIN_DIR="$I" CC_PROFILES_URL="$1" bash < install.sh; }
echo original > "$TMP/clone"; ln -s "$TMP/clone" "$I/cc-profile"
inst "file://$PWD/bin/cc-profile" >/dev/null 2>&1 || fail "install failed"
[ -x "$I/cc-profile" ] && cmp -s bin/cc-profile "$I/cc-profile" || fail "installed file is wrong"
[ "$(cat "$TMP/clone")" = original ] || fail "install wrote through a symlink"
echo "<html>" > "$TMP/junk"
for u in "$TMP/junk" "$TMP/missing"; do
  if inst "file://$u" >/dev/null 2>&1; then fail "installed from a bad download"; fi
done
cmp -s bin/cc-profile "$I/cc-profile" || fail "failed install damaged the existing one"
[ "$(ls -A "$I")" = cc-profile ] || fail "install left temp files behind"
# alias written to every existing shell profile; stale one updated in place
grep -Fxq "alias aic='cc-profile'" "$HOME/.zshrc" || fail "cc alias missing from .zshrc"
grep -Fxq "alias aic='cc-profile'" "$HOME/.profile" || fail "cc alias missing from .profile"
grep -Fxq "alias aic cc-profile" "$HOME/.config/fish/config.fish" || fail "cc alias missing from fish config"
grep -Fxq "alias aic='cc-profile'" "$HOME/.bashrc" || fail "stale cc alias not updated in .bashrc"
grep -Fq "alias aic=custom" "$HOME/.bashrc" && fail "stale cc alias left behind in .bashrc"
[ "$(grep -cF "alias aic='cc-profile'" "$HOME/.bashrc")" = 1 ] || fail "cc alias duplicated in .bashrc"
[ -e "$HOME/.bashrc.bak" ] && fail "sed backup left behind"
# re-installing updates the binary and leaves exactly one alias everywhere
echo stale > "$I/cc-profile"
inst "file://$PWD/bin/cc-profile" >/dev/null 2>&1 || fail "re-install failed"
cmp -s bin/cc-profile "$I/cc-profile" || fail "re-install did not update the binary"
[ "$(grep -cF "alias aic='cc-profile'" "$HOME/.zshrc")" = 1 ] || fail "cc alias duplicated on re-install"
[ "$(grep -cF "alias aic='cc-profile'" "$HOME/.bashrc")" = 1 ] || fail "cc alias duplicated on re-install in .bashrc"

# --- CC_CLAUDE_ARGS: split on whitespace, no glob expansion ---
out=$(CC_CLAUDE_ARGS='--flag extra' $CC_BIN t1 hi)
[ "$out" = "$DIR
arg:--flag
arg:extra
arg:hi" ] || fail "CC_CLAUDE_ARGS not split: $out"

# --- endpoint: --settings= form is also rejected ---
printf 'k' | $CC_BIN add gw2 --base-url https://gw.example --key-stdin >/dev/null
if cc_gw2 --settings=x >/dev/null 2>&1; then fail "--settings= allowed on an endpoint profile"; fi
$CC_BIN delete gw2 -y >/dev/null

# --- launcher: stale content is rewritten, foreign files untouched ---
printf '#!/usr/bin/env bash\n# cc-profiles launcher for %s\nstale\n' "$TMP/root/t1" > "$L/cc_t1"
$CC_BIN t1 >/dev/null
grep -q 'exec' "$L/cc_t1" || fail "stale launcher not rewritten"

# --- delete: -y before the name works ---
$CC_BIN delete -y t1 >/dev/null
[ -e "$DIR" ] && fail "delete -y <name> did not remove profile"

# --- add: duplicate value flags are rejected ---
if printf 'k' | $CC_BIN add dup --base-url https://x --base-url https://y --key-stdin >/dev/null 2>&1; then fail "duplicate --base-url accepted"; fi
[ -e "$TMP/root/dup" ] && fail "duplicate-flag add left a profile behind"

# --- symlink guard: a symlinked profile dir is refused, target untouched ---
mkdir -p "$TMP/victim"; echo keep > "$TMP/victim/keep"
ln -s "$TMP/victim" "$TMP/root/linked"
if $CC_BIN linked </dev/null >/dev/null 2>&1; then fail "used a symlinked profile dir"; fi
if $CC_BIN delete linked -y >/dev/null 2>&1; then fail "deleted through a symlinked profile dir"; fi
[ "$(cat "$TMP/victim/keep")" = keep ] || fail "symlink guard damaged the target"
rm "$TMP/root/linked"

# --- python3 missing: profile still seeds an empty .claude.json ---
mkdir -p "$TMP/nopybin"
for f in /usr/bin/* /bin/*; do case "${f##*/}" in python*|*) [ -e "$TMP/nopybin/${f##*/}" ] || ln -s "$f" "$TMP/nopybin/${f##*/}" 2>/dev/null || true;; esac; done
rm -f "$TMP/nopybin"/python*
PATH="$TMP/bin:$TMP/launchers:$TMP/nopybin" CC_PROFILE_SRC="$TMP/src" $CC_BIN nopy >/dev/null 2>&1 || true
[ "$(cat "$TMP/root/nopy/.claude.json")" = '{}' ] || fail "no-python3 fallback did not create empty .claude.json"

# --- edit: endpoint merge, rotation, guards ---
printf 'k1' | $CC_BIN add e1 --base-url https://gw.example --key-stdin --model m1 --small-model s1 >/dev/null
E1="$TMP/root/e1/endpoint.json"
printf 'k2' | $CC_BIN edit e1 --model m2 >/dev/null
grep -q '"ANTHROPIC_MODEL": "m2"' "$E1" || fail "edit --model did not update"
grep -q '"ANTHROPIC_API_KEY": "k1"' "$E1" || fail "edit --model dropped the key"
grep -q '"ANTHROPIC_DEFAULT_HAIKU_MODEL": "s1"' "$E1" || fail "edit --model dropped small model"
printf 'k3' | $CC_BIN edit e1 --key-stdin >/dev/null
grep -q '"ANTHROPIC_API_KEY": "k3"' "$E1" || fail "edit did not rotate to API key"
grep -q AUTH_TOKEN "$E1" && fail "edit kept old token var"
before=$(cat "$E1")
if $CC_BIN edit e1 >/dev/null 2>&1; then fail "bare edit accepted"; fi
if $CC_BIN edit missing --model x >/dev/null 2>&1; then fail "edit of unknown profile accepted"; fi
if printf 'k' | $CC_BIN edit e1 --base-url ftp://x --key-stdin >/dev/null 2>&1; then fail "edit accepted bad base URL"; fi
if printf 'k' | $CC_BIN edit e1 --base-url https://x --base-url https://y --key-stdin >/dev/null 2>&1; then fail "edit accepted duplicate --base-url"; fi
if $CC_BIN edit t1 --model x >/dev/null 2>&1; then fail "edit --model on non-endpoint profile accepted"; fi
[ "$(cat "$E1")" = "$before" ] || fail "failed edit changed endpoint.json"

# --- edit: rename ---
$CC_BIN add rn </dev/null >/dev/null
$CC_BIN edit rn --rename rn2 >/dev/null
[ -d "$TMP/root/rn2" ] || fail "rename did not move the profile"
[ -e "$TMP/root/rn" ] && fail "rename left the old profile"
[ -x "$L/cc_rn2" ] || fail "rename did not create the new launcher"
[ -e "$L/cc_rn" ] && fail "rename left the old launcher"
[ "$(cc_rn2)" = "$TMP/root/rn2" ] || fail "renamed launcher runs the wrong dir"
$CC_BIN add other </dev/null >/dev/null
if $CC_BIN edit rn2 --rename other >/dev/null 2>&1; then fail "rename onto an existing profile accepted"; fi
$CC_BIN delete other -y >/dev/null
$CC_BIN delete rn2 -y >/dev/null

# --- edit: shared/private toggles ---
mkdir -p "$TMP/src2"; printf '{"x":1}\n' > "$TMP/src2/settings.json"
CC_PROFILE_SRC="$TMP/src2" $CC_BIN add tg </dev/null >/dev/null
[ -L "$TMP/root/tg/settings.json" ] || fail "toggle test profile did not link settings.json"
CC_PROFILE_SRC="$TMP/src2" $CC_BIN edit tg --private settings.json >/dev/null
[ ! -L "$TMP/root/tg/settings.json" ] || fail "--private left the symlink"
[ "$(cat "$TMP/root/tg/settings.json")" = '{"x":1}' ] || fail "--private did not copy the file"
grep -q '"private"' "$TMP/root/tg/.cc-profile.json" || fail "private list not persisted"
CC_PROFILE_SRC="$TMP/src2" $CC_BIN tg >/dev/null
[ ! -L "$TMP/root/tg/settings.json" ] || fail "launch re-linked a private item"
CC_PROFILE_SRC="$TMP/src2" $CC_BIN edit tg --shared settings.json >/dev/null
[ -L "$TMP/root/tg/settings.json" ] || fail "--shared did not re-link"
if $CC_BIN edit tg --private nope >/dev/null 2>&1; then fail "--private accepted unknown item"; fi
$CC_BIN delete tg -y >/dev/null

# --- interactive picker: reserved/invalid/symlinked dirs are not profiles ---
mkdir -p "$TMP/menu-root"/{add,delete,edit,box}
ln -s "$TMP/victim" "$TMP/menu-root/linked"
cat > "$TMP/tty_menu.py" <<'PY'
import os, pty, select, sys
expected = sys.argv[1].encode()
pid, fd = pty.fork()
if pid == 0:
    os.execvp("bash", ["bash", "-c", os.environ["CC_BIN"]])
buf, answered = b"", False
while True:
    if not select.select([fd], [], [], 10)[0]:
        os.kill(pid, 9); sys.exit("timed out: %r" % buf)
    try: chunk = os.read(fd, 1024)
    except OSError: break
    if not chunk: break
    buf += chunk
    if not answered and b"Choose: " in buf:
        os.write(fd, b"1\n"); answered = True
status = os.waitpid(pid, 0)[1]
assert answered, "no Choose prompt: %r" % buf
assert b"1) box" in buf, "first option is not the only real profile: %r" % buf
for bad in (b") add", b") delete", b") edit", b") linked"):
    assert bad not in buf, "picker listed unusable entry %r: %r" % (bad, buf)
assert expected in buf, "stub did not run for box: %r" % buf
sys.exit(0 if status == 0 else 1)
PY
CC_PROFILE_ROOT="$TMP/menu-root" CC_BIN="$CC_BIN" python3 "$TMP/tty_menu.py" "$TMP/menu-root/box" \
  || fail "interactive picker listed a reserved/invalid/symlinked dir or picked the wrong profile"

echo "ok"
