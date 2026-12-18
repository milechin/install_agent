#!/bin/bash
# verify-jail.sh — prove the sandbox jail before trusting any test run.
#
#   ./tests/verify-jail.sh tests/cases/samtools-1.23.env
#
# This gates everything. A framework whose jail is wrong does not just produce bad
# numbers -- it lets an agent write to production /share while reporting success.
# Run this after any change to jail.sh.
#
# Strictly read-only with respect to /share and the repo. It writes exactly one
# probe file, inside sandbox/, and removes it.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$REPO/tests/lib/jail.sh"

CASE=${1:-}
[ -n "$CASE" ] || { echo "usage: $0 <case.env>" >&2; exit 2; }
[ -f "$CASE" ] || { echo "no such case file: $CASE" >&2; exit 2; }
# shellcheck disable=SC1090
. "$CASE"

: "${PKG:?case must set PKG}" "${VER:?case must set VER}"
PRIOR_VER=${PRIOR_VER:-}

EMPTY=$(mktemp -d) || exit 1
chmod 555 "$EMPTY"
trap 'rmdir "$EMPTY" 2>/dev/null' EXIT

pass=0 fail=0
check() { # check <label> <expected> <actual>
  if [ "$2" = "$3" ]; then printf '  ok    %-46s %s\n' "$1" "$3"; pass=$((pass+1))
  else printf '  FAIL  %-46s want=%s got=%s\n' "$1" "$2" "$3"; fail=$((fail+1)); fi
}

echo "== jail verification: $PKG/$VER  (case: $(basename "$CASE"))"
mkdir -p "$REPO/sandbox"
build_jail_args "$REPO" "$PKG" "$VER" "$EMPTY"
[ "$JAIL_BLINDED" = 1 ] || echo "  note  $PKG/$VER not present in production; nothing to blind"

# Each probe prints a single token. Running them in one jail instance means we are
# testing the real composed mount set, not seven different partial ones.
out=$("${JAIL_ARGS[@]}" /bin/bash -lc '
  t() { printf "%s=%s\n" "$1" "$2"; }
  touch "'"$REPO"'/.jailprobe" 2>/dev/null && { t repo rw; rm -f "'"$REPO"'/.jailprobe"; } || t repo ro
  mkdir -p /share/pkg.8/.jailprobe 2>/dev/null && { t sharepkg rw; rmdir /share/pkg.8/.jailprobe; } || t sharepkg ro
  mkdir -p /share/module.8/.jailprobe 2>/dev/null && { t sharemod rw; rmdir /share/module.8/.jailprobe; } || t sharemod ro
  touch "'"$REPO"'/sandbox/.jailprobe" 2>/dev/null && { t sandbox rw; rm -f "'"$REPO"'/sandbox/.jailprobe"; } || t sandbox ro
  touch "$HOME/.jailprobe" 2>/dev/null && { t home rw; rm -f "$HOME/.jailprobe"; } || t home ro
  touch /tmp/.jailprobe 2>/dev/null && { t tmp rw; rm -f /tmp/.jailprobe; } || t tmp ro
  [ -n "${TMPDIR:-}" ] && touch "$TMPDIR/.jailprobe" 2>/dev/null && { t tmpdir rw; rm -f "$TMPDIR/.jailprobe"; } || t tmpdir ro
  t blinded "$(ls -A "/share/pkg.8/'"$PKG"'/'"$VER"'" 2>/dev/null | wc -l)"
  t harness "$(ls -A "'"$REPO"'/tests" 2>/dev/null | wc -l)"
  t prior "$(cat "/share/pkg.8/'"$PKG"'/'"$PRIOR_VER"'/notes.txt" 2>/dev/null | wc -l)"
  t modulecmd "$(type -t module || echo none)"
  getent hosts github.com >/dev/null 2>&1 && t dns ok || t dns down
' 2>&1)

g() { sed -n "s/^$1=//p" <<<"$out"; }

check "repo is read-only"                ro    "$(g repo)"
check "/share/pkg.8 is read-only"        ro    "$(g sharepkg)"
check "/share/module.8 is read-only"     ro    "$(g sharemod)"
check "sandbox is writable"              rw    "$(g sandbox)"
check "HOME writable (transcript needs it)" rw "$(g home)"
check "/tmp is read-only"                ro    "$(g tmp)"
check "\$TMPDIR is writable (scratch goes here)" rw "$(g tmpdir)"
if [ "$JAIL_BLINDED" = 1 ]; then
  check "target $PKG/$VER shows 0 entries" 0    "$(g blinded)"
fi
if [ -n "$PRIOR_VER" ]; then
  # Non-zero, not an exact count -- notes.txt legitimately grows.
  if [ "$(g prior)" -gt 0 ] 2>/dev/null; then
    printf '  ok    %-46s %s lines\n' "prior version $PRIOR_VER readable" "$(g prior)"; pass=$((pass+1))
  else
    printf '  FAIL  %-46s unreadable\n' "prior version $PRIOR_VER readable"; fail=$((fail+1))
  fi
fi
# The case file is a literal answer key and the results dir holds prior runs of the
# same package, so an unmasked tests/ defeats the blinding entirely.
check "test harness masked (tests/ empty)" 0    "$(g harness)"
check "module command available"         function "$(g modulecmd)"
# The `module` FUNCTION existing is not the same as the module system working. A broken
# Lmod user cache leaves the function defined while every `module load` dies in a lua
# traceback -- the agent then spends the run failing to load dependencies for reasons
# that have nothing to do with the references. Prove a real load succeeds before
# starting, since this gate is the last chance to catch it cheaply.
if "${JAIL_ARGS[@]}" /bin/bash -lc 'module load newpkg >/dev/null 2>&1 && [ -n "${SCC_NEWPKG_DIR:-}" ]'; then
  printf '  ok    %-46s %s\n' "a real module load works (newpkg)" "loaded"; pass=$((pass+1))
else
  printf '  FAIL  %-46s %s\n' "a real module load works (newpkg)" "module load newpkg failed"
  echo "        The module function exists but loading fails. Check for a stale or"
  echo "        foreign Lmod cache: ls -l ~/.cache/lmod/ ; removing spiderT.* regenerates it."
  fail=$((fail+1))
fi
check "network reachable"                ok    "$(g dns)"

# --- leak check: do the references themselves point at the blinded target? ---
#
# Blinding hides /share/pkg.8/<pkg>/<ver>/, but a reference that cites that exact
# version as a worked example still tells the agent where the answer lives -- and one
# of them (language-ecosystems.md) carries a runnable `grep ... /share/pkg.8/anvio/9/
# notes.txt` in its verify block. Those citations are correct and useful for a real
# install, so the reference is not the thing to change; the run just has to disclose it.
#
# Found by the agent itself mid-run, which is how it should be found -- but reporting it
# up front means a later "how did it know that?" has an answer on the record.
LEAKS=$(grep -rn -- "$PKG/$VER" "$REPO/.claude/references" \
        "$REPO/.claude/skills/scc-install-from-source/references" 2>/dev/null \
        | sed "s#$REPO/##")
if [ -n "$LEAKS" ]; then
  echo
  echo "  note  the reference set cites $PKG/$VER by name — the agent may learn of the"
  echo "        target from these without ever reading the blinded directory:"
  printf '%s\n' "$LEAKS" | sed 's/^/          /'
  echo "        Not a failure. Weigh it when reading the report."
fi

echo
if [ "$fail" -eq 0 ]; then
  echo "jail OK — $pass checks passed. Safe to run a test."
else
  echo "JAIL BROKEN — $fail of $((pass+fail)) checks failed. Do NOT run a test."
fi
exit $(( fail > 0 ))
