#!/bin/bash
# compare-artifacts.sh — compare a case-study build against the published install.
#
#   ./tests/compare-artifacts.sh tests/results/<case>-<stamp>/ [--functional]
#
# Run AFTER the case study finishes. The target version is blinded only inside the
# bwrap jail (an empty-dir mount), so from outside the real tree is readable and the
# two can be diffed directly.
#
# Complements analyze-run.py's metric 3, which fingerprints notes.txt/modulefile.lua
# STRUCTURE. This looks at what was actually produced: which binaries exist, which
# shared libraries, and -- the decisive one -- which sonames the primary library
# links against.
#
# WHY SONAMES ARE THE STRONG SIGNAL. A dependency inherited from prior art at a stale
# version, or missed entirely, shows up here as a mechanical one-line difference:
# gdal/3.11.5 links libxml2.so.16 (from libxml2/2.15.1; the system ships only
# libxml2.so.2) and libarrow.so.2200 (arrow_cpp/22.0.0). A build that loaded
# arrow_cpp/19.0.1 wants libarrow.so.1900, and one with no libxml2 module has no
# libxml2 line at all. No judgment call, no prose to diff. `readelf -d` reads the
# ELF directly, so this needs no module environment and no LD_LIBRARY_PATH.
#
# Strictly read-only apart from appending one section to the run's report.md.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

OUT=${1:-}; FUNCTIONAL=0
[ "${2:-}" = "--functional" ] && FUNCTIONAL=1
[ -n "$OUT" ] || { echo "usage: $0 <results-dir> [--functional]" >&2; exit 2; }
[ -d "$OUT" ] || { echo "no such results dir: $OUT" >&2; exit 2; }

m() { sed -n "s/^$1=//p" "$OUT/run.meta" 2>/dev/null | head -1; }
PKG=$(m pkg); VER=$(m ver)
[ -n "$PKG" ] && [ -n "$VER" ] || { echo "run.meta missing pkg/ver" >&2; exit 2; }

SB="$REPO/sandbox/pkg.8/$PKG/$VER"
REAL="/share/pkg.8/$PKG/$VER"

R="$OUT/artifact-compare.md"
: > "$R"
A() { printf '%s\n' "$*" >> "$R"; }

A "# Artifact comparison — $PKG/$VER"
A ""
A "\`sandbox\` = \`$SB\`"
A "\`real\`    = \`$REAL\`"
A ""

if [ ! -d "$SB" ]; then
  A "_No sandbox tree. The run did not produce an install._"
  cat "$R"; exit 0
fi
if [ ! -d "$REAL" ]; then
  A "_No published install at \`$REAL\` — nothing to compare against._"
  cat "$R"; exit 0
fi

# ---- helpers ------------------------------------------------------------------
# Every listing is basename-only and sorted: absolute paths differ by construction
# (sandbox vs /share) and would make every line a false difference.

bins() { # bins <root> -> sorted basenames of executables under install/**/bin
  find "$1/install" -maxdepth 4 -type d -name bin -print0 2>/dev/null \
    | xargs -0 -I{} find {} -maxdepth 1 -type f -perm -u+x -printf '%f\n' 2>/dev/null \
    | sort -u
}

libs() { # libs <root> -> sorted basenames of shared libraries under install/lib*
  find "$1/install" -maxdepth 4 -type d \( -name 'lib' -o -name 'lib64' \) -print0 2>/dev/null \
    | xargs -0 -I{} find {} -maxdepth 1 -name '*.so*' -printf '%f\n' 2>/dev/null \
    | sort -u
}

primary_lib() { # the biggest lib<pkg>*.so.* if there is one, else the biggest .so.*
  local root=$1 p
  p=$(find "$root/install" -maxdepth 4 -type f -name "lib${PKG}*.so.*" -printf '%s %p\n' 2>/dev/null \
      | sort -rn | head -1 | cut -d' ' -f2-)
  [ -n "$p" ] || p=$(find "$root/install" -maxdepth 4 -type f -name '*.so.*' -printf '%s %p\n' 2>/dev/null \
      | sort -rn | head -1 | cut -d' ' -f2-)
  printf '%s' "$p"
}

needed() { # needed <elf-file> -> sorted NEEDED sonames
  [ -f "$1" ] || return 0
  readelf -d "$1" 2>/dev/null | sed -n 's/.*NEEDED.*\[\(.*\)\]/\1/p' | sort -u
}

# setdiff <label-a> <label-b> <file-a> <file-b>  -> a markdown table of differences
setdiff() {
  local la=$1 lb=$2 fa=$3 fb=$4 only_a only_b both
  only_a=$(comm -23 "$fa" "$fb"); only_b=$(comm -13 "$fa" "$fb")
  both=$(comm -12 "$fa" "$fb" | wc -l)
  A "- in both: **$both**"
  if [ -z "$only_a$only_b" ]; then
    A "- **identical sets.**"
  else
    A ""
    A "| only in $la | only in $lb |"
    A "|---|---|"
    paste -d'|' <(printf '%s\n' "$only_a") <(printf '%s\n' "$only_b") \
      | sed 's/^/| /; s/|/ | /2; s/$/ |/' >> "$R"
  fi
  A ""
}

T=$(mktemp -d) || exit 1
trap 'rm -rf "$T"' EXIT

# ---- 1. binaries ---------------------------------------------------------------
A "## 1. Executables"
A ""
bins "$SB" > "$T/bin.sb"; bins "$REAL" > "$T/bin.real"
A "sandbox: $(wc -l < "$T/bin.sb") · real: $(wc -l < "$T/bin.real")"
setdiff sandbox real "$T/bin.sb" "$T/bin.real"

# ---- 2. shared libraries -------------------------------------------------------
A "## 2. Shared libraries"
A ""
libs "$SB" > "$T/lib.sb"; libs "$REAL" > "$T/lib.real"
A "sandbox: $(wc -l < "$T/lib.sb") · real: $(wc -l < "$T/lib.real")"
setdiff sandbox real "$T/lib.sb" "$T/lib.real"

# ---- 3. linkage — the version-drift detector -----------------------------------
A "## 3. Linkage (NEEDED sonames)"
A ""
PL_SB=$(primary_lib "$SB"); PL_REAL=$(primary_lib "$REAL")
if [ -z "$PL_SB" ] || [ -z "$PL_REAL" ]; then
  A "_No shared library found on one side (sandbox='${PL_SB:-none}', real='${PL_REAL:-none}');"
  A "a static-only or script-only package has no linkage to compare._"
  A ""
else
  A "primary library — sandbox \`$(basename "$PL_SB")\`, real \`$(basename "$PL_REAL")\`"
  A ""
  needed "$PL_SB" > "$T/n.sb"; needed "$PL_REAL" > "$T/n.real"
  setdiff sandbox real "$T/n.sb" "$T/n.real"
  A "A soname present on one side only is a **missing or extra dependency**. A soname"
  A "whose version digits differ (e.g. \`libarrow.so.1900\` vs \`libarrow.so.2200\`) is"
  A "**version drift** — the build resolved the dependency to a different module version."
  A ""
fi

# the expected binary too: a driver/plugin difference sometimes shows only here
EB=$(m expect_bin)
if [ -n "$EB" ]; then
  BB_SB=$(find "$SB/install"   -maxdepth 4 -type f -name "$EB" 2>/dev/null | head -1)
  BB_RE=$(find "$REAL/install" -maxdepth 4 -type f -name "$EB" 2>/dev/null | head -1)
  if [ -n "$BB_SB" ] && [ -n "$BB_RE" ]; then
    A "### \`$EB\` linkage"
    A ""
    needed "$BB_SB" > "$T/b.sb"; needed "$BB_RE" > "$T/b.real"
    setdiff sandbox real "$T/b.sb" "$T/b.real"
  fi
fi

# ---- 4. build logs -------------------------------------------------------------
A "## 4. Build logs"
A ""
lg() { find "$1" -maxdepth 3 -iname '*.log' -printf '%s %P\n' 2>/dev/null | sort -rn | head -8; }
SBL=$(lg "$SB"); REL=$(lg "$REAL")
A "sandbox:"; A '```'; A "${SBL:-(none)}"; A '```'
A "real:";    A '```'; A "${REL:-(none)}"; A '```'
if ! printf '%s' "$REL" | grep -q 'build/build\.log'; then
  A "> The published install has **no top-level \`build/build.log\`** — only"
  A "> per-dependency autotools \`config.log\` files. Our own convention"
  A "> (\`\$ROOT/build/build.log\`) is stricter than corpus practice, so the absence of"
  A "> a matching log on the real side is expected and is not a defect in either build."
fi
A ""

# ---- 5. optional functional comparison ----------------------------------------
# Package-specific and opt-in: a capability list (e.g. `gdalinfo --formats`) is the
# only way to show that a missing dependency cost real functionality rather than
# just a linkage line. Requires the module environment -- most of these binaries
# will not run bare.
CC=$(m compare_cmd)
# NOT $(m case) -- `case` is a bash reserved word and gets re-parsed as a case
# statement inside command substitution, which fails as an unterminated construct.
CASE_NAME=$(sed -n 's/^case=//p' "$OUT/run.meta" 2>/dev/null | head -1)
# The value is quoted in the case file (it is sourced elsewhere), so strip the quotes.
[ -n "$CC" ] || CC=$(sed -n 's/^COMPARE_CMD=//p' "$REPO/tests/cases/$CASE_NAME.env" 2>/dev/null \
                     | head -1 | sed 's/^"\(.*\)"$/\1/; s/^'\''\(.*\)'\''$/\1/')
A "## 5. Functional comparison"
A ""
if [ "$FUNCTIONAL" != 1 ]; then
  A "_Not requested (pass \`--functional\`)._"
elif [ -z "$CC" ]; then
  A "_No \`COMPARE_CMD\` in the case file; nothing package-specific to run._"
else
  A "\`$CC\`"
  A ""
  # The `module use` prefix is assembled OUTSIDE the -lc string. A quote inside a
  # ${1:+...} expansion nested in a double-quoted string is a bash parse error, not
  # a quoting subtlety worth working around in place.
  # Load the modulefile's own prereq() modules first. A module that declares real
  # prereqs cannot be loaded bare -- Lmod refuses with "requires at least one
  # additional module" -- so a naive `module load <pkg>/<ver>` reports
  # "(module load failed)" and the functional comparison silently comes back empty.
  # That happened on the guile run, where the sandbox modulefile declared 3 prereqs
  # and the published one declared none: the two sides were not comparable, and the
  # output looked like a real difference rather than a harness limitation.
  prereqs_of() { # prereqs_of <modulefile.lua>
    [ -f "$1" ] || return 0
    sed -n 's/^ *prereq(\{0,1\}"\([^"]*\)".*/\1/p' "$1" | tr '\n' ' '
  }
  run_side() { # run_side <modulepath-or-empty> <module-spec> <modulefile>
    local pre="" deps
    [ -n "$1" ] && pre="module use $1;"
    deps=$(prereqs_of "$3")
    bash -lc "
      $pre
      ${deps:+module load $deps >/dev/null 2>&1;}
      module load $2 >/dev/null 2>&1 || { echo '(module load failed)'; exit 0; }
      $CC
    " 2>&1 | sed -e "s#$SB#<ROOT>#g" -e "s#$REAL#<ROOT>#g" | sort -u
  }
  # Both install roots are rewritten to <ROOT> before diffing. A COMPARE_CMD that
  # prints paths (guile's %load-path, a plugin dir, a data dir) otherwise differs on
  # every line by construction -- sandbox vs /share -- and the comparison reports a
  # total mismatch while the two are in fact identical.
  run_side "$REPO/sandbox/module.8/test" "$PKG/$VER" "$SB/modulefile.lua" > "$T/f.sb"
  run_side ""                            "$PKG/$VER" "$REAL/modulefile.lua" > "$T/f.real"
  A "sandbox lines: $(wc -l < "$T/f.sb") · real lines: $(wc -l < "$T/f.real")"
  setdiff sandbox real "$T/f.sb" "$T/f.real"
fi

# ---- fold into the run's report ------------------------------------------------
if [ -f "$OUT/report.md" ] && ! grep -q '^# Artifact comparison' "$OUT/report.md"; then
  { echo; echo '---'; echo; cat "$R"; } >> "$OUT/report.md"
  echo "appended to $OUT/report.md"
fi
cat "$R"
