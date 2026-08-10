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
  t blinded "$(ls -A "/share/pkg.8/'"$PKG"'/'"$VER"'" 2>/dev/null | wc -l)"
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
check "module command available"         function "$(g modulecmd)"
check "network reachable"                ok    "$(g dns)"

echo
if [ "$fail" -eq 0 ]; then
  echo "jail OK — $pass checks passed. Safe to run a test."
else
  echo "JAIL BROKEN — $fail of $((pass+fail)) checks failed. Do NOT run a test."
fi
exit $(( fail > 0 ))
