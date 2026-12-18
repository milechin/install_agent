#!/bin/bash -l
#
# check-references.sh — validate the claims in the SCC reference files
#
#   references/                                            general SCC facts
#   skills/scc-install-from-source/references/             the install process
#
# STRICTLY READ-ONLY. This script never creates, modifies or deletes anything, never
# submits a job, and never provokes a system daemon. See "SAFETY" below.
#
#   ./scripts/check-references.sh              # tiers A + B
#   ./scripts/check-references.sh --corpus     # also the /share/pkg.8 corpus greps (WARN only)
#   ./scripts/check-references.sh --self-test  # prove the assertions can actually fail
#   ./scripts/check-references.sh --verbose    # print each condition
#
# SAFETY — deliberately NOT done, and why:
#   qsub/qrsh                  consumes allocation, occupies slots, charged to a project
#   triggering any reaper      emails the user AND systems staff; looks like abuse
#   triggering the OOM killer  it picks a victim on a SHARED node — can kill another user's job
#   newpkg                     creates directories under /share/pkg.8
#   create_test_dir.sh         creates a test/ directory
#   find_qsub.py               writes a CSV
#   nf_pkgtest / PkgAutoTest   submits jobs
#   singularity build/pull     multi-GB disk + network; needs scc-i01/i02
#   pip install / conda create network + disk
#   qstat -u '*', qhost -F     cluster-wide qmaster queries
#
set -uo pipefail

CORPUS=0; VERBOSE=0; SELFTEST=0; NET=0
for a in "$@"; do
  case "$a" in
    --corpus)    CORPUS=1 ;;
    --verbose|-v) VERBOSE=1 ;;
    --self-test) SELFTEST=1 ;;
    # Off by default: every other check in this suite is local and read-only, and
    # that property is worth keeping. --net is the only thing here that leaves the
    # cluster, and it only ever issues HEAD-like GETs to public raw.githubusercontent
    # URLs that upstream-recipes.md already tells the agent to fetch.
    --net)       NET=1 ;;
    --help|-h)   sed -n '2,30p' "$0"; exit 0 ;;
    *) echo "unknown option: $a (try --help)"; exit 2 ;;
  esac
done

if [ -t 1 ]; then R=$'\e[31m'; G=$'\e[32m'; Y=$'\e[33m'; B=$'\e[2m'; N=$'\e[0m'
else R=; G=; Y=; B=; N=; fi

nfail=0; nwarn=0; npass=0; nskip=0

# assert_fail <label> <reference-file> <condition>   — structural invariant; breakage = FAIL
assert_fail() {
  local label=$1 ref=$2 cond=$3
  [ "$VERBOSE" = 1 ] && echo "${B}    \$ $cond${N}"
  if eval "$cond" >/dev/null 2>&1; then
    printf '  %sok  %s %-58s %s(%s)%s\n' "$G" "$N" "$label" "$B" "$ref" "$N"; npass=$((npass+1))
  else
    printf '  %sFAIL%s %-58s %s(%s)%s\n' "$R" "$N" "$label" "$B" "$ref" "$N"; nfail=$((nfail+1))
  fi
}

# assert_warn <label> <reference-file> <condition>   — quantity that may legitimately drift
assert_warn() {
  local label=$1 ref=$2 cond=$3
  [ "$VERBOSE" = 1 ] && echo "${B}    \$ $cond${N}"
  if eval "$cond" >/dev/null 2>&1; then
    printf '  %sok  %s %-58s %s(%s)%s\n' "$G" "$N" "$label" "$B" "$ref" "$N"; npass=$((npass+1))
  else
    printf '  %sWARN%s %-58s %s(%s)%s\n' "$Y" "$N" "$label" "$B" "$ref" "$N"; nwarn=$((nwarn+1))
  fi
}

skip() { printf '  %sskip%s %-58s %s(%s)%s\n' "$B" "$N" "$1" "$B" "$2" "$N"; nskip=$((nskip+1)); }

# http <url> -> the status code, or 000 if the request never completed. Bounded so a
# hung endpoint cannot stall the suite.
http() { curl -sL -o /dev/null -w '%{http_code}' --max-time 20 "$1" 2>/dev/null || echo 000; }
head2() { echo; echo "== $1 =="; }

# ---------------------------------------------------------------- self-test
if [ "$SELFTEST" = 1 ]; then
  echo "Self-test — proves the helpers actually distinguish true from false."
  echo "No file is read, copied, corrupted or written."
  head2 "expect: ok, FAIL, ok, WARN"
  assert_fail "a true condition should pass"  "self-test" '[ 1 -eq 1 ]'
  assert_fail "a false condition should FAIL" "self-test" '[ 1 -eq 2 ]'
  assert_warn "a true condition should pass"  "self-test" 'echo abc | grep -q abc'
  assert_warn "a false condition should WARN" "self-test" 'echo abc | grep -q zzz'
  want_ok=2
  if [ "$NET" = 1 ]; then
    # Prove http() can tell a live endpoint from a dead one. Without this, every
    # --net assertion could be passing because the helper always returns the same
    # thing -- the failure mode the whole self-test exists to rule out.
    head2 "expect: ok, ok  (--net helper)"
    assert_fail "http() sees a real page as 200"   "self-test" '[ "$(http https://raw.githubusercontent.com/spack/spack-packages/develop/README.md)" = 200 ]'
    assert_fail "http() sees a bogus path as non-200" "self-test" '[ "$(http https://raw.githubusercontent.com/spack/spack-packages/develop/no-such-file-xyzzy)" != 200 ]'
    want_ok=4
  fi
  echo
  if [ "$nfail" = 1 ] && [ "$nwarn" = 1 ] && [ "$npass" = "$want_ok" ]; then
    echo "${G}self-test passed${N}: 1 FAIL + 1 WARN + $want_ok ok, exactly as expected."
    echo "A green run of the real suite therefore means 'checked and passed',"
    echo "not 'silently always passes'."
    exit 0
  fi
  echo "${R}self-test BROKEN${N}: got fail=$nfail warn=$nwarn pass=$npass, expected 1/1/$want_ok."
  exit 1
fi

# ---------------------------------------------------------------- preflight
module load newpkg >/dev/null 2>&1
# nextflow first: pkgautotest's prereq guard evaluates before nextflow takes effect,
# so `module load nextflow pkgautotest` on one line fails. Documented in
# testing-and-promotion.md -- and this preflight is a live demonstration of it.
module load nextflow >/dev/null 2>&1
module use /share/module.8/rcstools >/dev/null 2>&1   # rcstools is not on the default MODULEPATH
module load pkgautotest >/dev/null 2>&1
SP="${LMOD_PKG:-}/libexec/SitePackage.lua"
NP="${SCC_NEWPKG_DIR:-}/newpkg"
TPL="${SCC_NEWPKG_DIR:-}/templates"
GPUREAP=/usr/local/etc/low_gpu_util_reaper.pl
SCCSING=/usr/local/bin/scc-singularity

echo "check-references.sh — read-only validation of the SCC reference files"
echo "host=$(hostname -s)  NSLOTS=${NSLOTS:-UNSET}"

# An unset module variable used bare inside an assert's eval kills the WHOLE suite:
# `set -u` makes the unbound expansion fatal, and eval runs in this shell, so the
# script exits 1 mid-run with no summary and no FAIL line. That happened for real --
# a corrupt ~/.cache/lmod/spiderT.* made `module load newpkg` fail, and the suite
# stopped after 50 lines looking like it had simply ended. Silent truncation is the
# one outcome this script must never produce, so check the preconditions up front.
for v in SCC_NEWPKG_DIR LMOD_PKG; do
  if [ -z "${!v:-}" ]; then
    echo
    echo "${R}PRECONDITION FAILED${N}: \$$v is unset — a module load failed in preflight."
    echo "  Everything below would be scored against a broken environment, so stopping."
    echo "  Common cause: a corrupt Lmod user cache. Inspect ~/.cache/lmod/ and, if the"
    echo "  spiderT files are the problem, remove them (they regenerate) and re-run:"
    echo "      module load newpkg     # should print no lua traceback"
    exit 2
  fi
done

# Locate the two reference sets relative to this script, so the check works from anywhere.
REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
GENREF="$REPO/references"
INSREF="$REPO/skills/scc-install-from-source/references"

head2 "Layout — general facts vs install process"
assert_fail "general references live in references/" "layout" "[ -d '$GENREF' ]"
assert_fail "install references live under the skill" "layout" "[ -d '$INSREF' ]"
assert_fail "general: wiki.md" "layout" "[ -f '$GENREF/wiki.md' ]"
for f in scc-environment lmod sge-job-settings job-failures build-failures gpu-and-cuda mpi-and-openmp containers-singularity language-ecosystems; do
  assert_fail "general: $f.md" "layout" "[ -f '$GENREF/$f.md' ]"
  assert_fail "  ...carries a 'When installing software' section" "$f.md" \
    "grep -q '^## When installing software' '$GENREF/$f.md'"
done
for f in newpkg notes-and-modulefile-template install-styles testing-and-promotion finding-prior-installs upstream-recipes rcs-conventions; do
  assert_fail "install: $f.md" "layout" "[ -f '$INSREF/$f.md' ]"
done
assert_fail "no general reference left inside the skill" "layout" \
  "! ls '$INSREF'/{scc-environment,lmod,sge-job-settings,job-failures,build-failures,gpu-and-cuda,mpi-and-openmp,containers-singularity,language-ecosystems}.md 2>/dev/null | grep -q ."
assert_fail "every cross-file markdown link resolves" "layout" \
  "for d in '$GENREF' '$INSREF'; do for f in \$d/*.md; do for t in \$(grep -ohE '\\]\\(([./a-z-]+)\\.md\\)' \"\$f\" | sed 's/](\\(.*\\))/\\1/'); do [ -f \"\$d/\$t\" ] || exit 1; done; done; done"

SKILLMD="$INSREF/../SKILL.md"
AGENTMD="$REPO/agents/scc-build.md"
assert_fail "every reference path cited in SKILL.md exists" "SKILL.md" \
  "for p in \$(grep -ohE '(\\\$\\{CLAUDE_PLUGIN_ROOT\\}/|\\\$\\{CLAUDE_SKILL_DIR\\}/)?references/[a-z-]+\\.md' '$SKILLMD' | sort -u); do case \$p in \\\${CLAUDE_PLUGIN_ROOT}/*) f=\"$REPO/\${p#*/}\";; \\\${CLAUDE_SKILL_DIR}/*) f=\"$INSREF/../\${p#*/}\";; *) f=\"$INSREF/../\$p\";; esac; [ -f \"\$f\" ] || { echo \"missing: \$p\" >&2; exit 1; }; done"
assert_fail "every reference path cited in scc-build.md exists" "scc-build.md" \
  "for p in \$(grep -ohE '\\\$\\{CLAUDE_PLUGIN_ROOT\\}/[a-z/-]*references/[a-z-]+\\.md' '$AGENTMD' | sort -u); do [ -f \"$REPO/\${p#*/}\" ] || exit 1; done"
assert_fail "SKILL.md routes both reference sets" "SKILL.md" \
  "grep -qF '\${CLAUDE_PLUGIN_ROOT}/references/' '$SKILLMD' && grep -q 'references/finding-prior-installs.md' '$SKILLMD'"
assert_fail "no file points at the old .claude/ layout" "layout" \
  "! grep -rIlE '\\.claude/(references|skills|agents)' '$REPO/skills' '$REPO/agents' '$REPO/references' '$REPO/scripts' '$REPO/CLAUDE.md' '$REPO/README.md' --exclude=wiki-index.md"
assert_fail "plugin.json names the plugin" "layout" \
  "grep -q '\"name\": \"install-agent\"' '$REPO/.claude-plugin/plugin.json'"
assert_fail "SKILL.md does not contradict the notes.txt path convention" "SKILL.md" \
  "! grep -q 'Use absolute .*paths in .notes.txt' '$SKILLMD'"
assert_fail "SKILL.md requires dependency modules to resolve via module avail/load" "SKILL.md" \
  "grep -q 'is not a module' '$SKILLMD' && grep -q 'module avail <dep>' '$SKILLMD'"
assert_fail "wiki.md explains the generated index" "wiki.md" \
  "grep -q 'wiki-index.md' '$GENREF/wiki.md' && grep -q 'index --check' '$GENREF/wiki.md'"
assert_fail "the published/unpublished recipe is case-insensitive" "finding-prior-installs.md" \
  "grep -q 'ipath' '$INSREF/finding-prior-installs.md'"
assert_fail "SKILL.md rule 5 forbids leaving the node without approval" "SKILL.md" \
  "grep -q 'Never leave this node without approval' '$SKILLMD'"
assert_fail "scc-build.md forbids ssh and knows the build-node exception" "scc-build.md" \
  "grep -q 'Never change host' '$AGENTMD' && grep -q 'scc-i01' '$AGENTMD'"
assert_fail "containers ref documents the image cache redirect" "containers-singularity.md" \
  "grep -q 'SINGULARITY_CACHEDIR' '$GENREF/containers-singularity.md'"
assert_fail "containers ref names the build nodes and says builds there have no NSLOTS" "containers-singularity.md" \
  "grep -q 'scc-i01' '$GENREF/containers-singularity.md' && grep -q 'NSLOTS. is unset' '$GENREF/containers-singularity.md'"
assert_fail "scc-environment.md sends the reader to the wiki for the module trees" "scc-environment.md" \
  "grep -q 'wiki.md' '$GENREF/scc-environment.md'"
assert_fail "the three package roots are pkg, pkg.7, pkg.8" "scc-environment.md" \
  "[ -d /share/pkg ] && [ -d /share/pkg.7 ] && [ -d /share/pkg.8 ]"
assert_fail "SKILL.md routes step 8 to the shipped test examples" "SKILL.md" \
  "grep -q 'Do not invent assertions' '$SKILLMD' && grep -q 'shell_error.sh' '$SKILLMD'"
assert_fail "testing ref explains the PkgAutoTest pass condition" "testing-and-promotion.md" \
  "grep -q 'log_error_count' '$INSREF/testing-and-promotion.md' && grep -q 'Pass criterion' '$INSREF/testing-and-promotion.md'"
assert_fail "the cited PkgAutoTest README path resolves" "testing-and-promotion.md" \
  "[ -n \"\${SCC_PKGAUTOTEST_DIR:-}\" ] && [ -f \"\$SCC_PKGAUTOTEST_DIR/README.md\" ]"
assert_fail "no stale bash_tests.txt citation in further reading" "testing-and-promotion.md" \
  "! grep -q 'bash_tests.txt. example patterns' '$INSREF/testing-and-promotion.md'"
assert_fail "lmod.md explains why Java modules need get_java_opt" "lmod.md" \
  "grep -q 'why Java modules need it' '$GENREF/lmod.md' && grep -q 'ActiveProcessorCount' '$GENREF/lmod.md'"
assert_fail "get_java_opt still sets java.io.tmpdir from TMPDIR" "lmod.md" \
  "grep -q 'java.io.tmpdir' \"\$LMOD_PKG/libexec/SitePackage.lua\""
assert_fail "JDK_TOOLS_OPTIONS is still a single-modulefile anomaly" "lmod.md" \
  "[ \"\$(grep -l 'JDK_TOOLS_OPTIONS' /share/pkg.8/*/*/modulefile.lua 2>/dev/null | wc -l)\" -le 2 ]"
assert_fail "the 'All N rules apply' line matches the number of rules" "SKILL.md" \
  "n=\$(awk '/^## Operating rules/,/^## Practice/' '$SKILLMD' | grep -cE '^[0-9]+\\. \\*\\*'); w=\$(grep -oE 'All (four|five|six|seven) rules apply' '$SKILLMD' | awk '{print \$2}'); case \$w in four) e=4;; five) e=5;; six) e=6;; seven) e=7;; *) e=0;; esac; [ \"\$n\" -eq \"\$e\" ]"
assert_fail "SKILL.md rule 6 requires download provenance approval" "SKILL.md" \
  "grep -q 'Every external download needs its source approved' '$SKILLMD' && grep -q 'search result / inferred' '$SKILLMD' && grep -q 'All six rules apply' '$SKILLMD'"
assert_fail "step 4 warns a same-host checksum proves little" "SKILL.md" \
  "grep -q 'same host and path' '$SKILLMD'"
assert_fail "scc-build.md forbids fetching from unapproved URLs" "scc-build.md" \
  "grep -q 'Never fetch from a URL you were not given' '$AGENTMD'"
assert_warn "non-TLS downloads in the corpus still ~42" "SKILL.md" \
  "n=\$(cd /share/pkg.8 && grep -lIE 'wget[^|]*http://|curl[^|]*http://' */*/notes.txt 2>/dev/null | wc -l); [ \"\$n\" -ge 20 ] && [ \"\$n\" -le 80 ]"
assert_fail "the package directory roles are documented" "newpkg.md" \
  "grep -q 'What each directory is for' '$INSREF/newpkg.md' && grep -q 'out-of-tree' '$SKILLMD'"
assert_fail "build.log goes in build/, not install/" "SKILL.md" \
  "! grep -q 'install/build.log' '$SKILLMD' && ! grep -q 'install/build.log' '$AGENTMD' && grep -q 'build/build.log' '$SKILLMD'"
assert_warn "build/ still holds more logs than install/" "newpkg.md" \
  "b=\$(ls -d /share/pkg.8/*/*/build/*.log 2>/dev/null | wc -l); i=\$(ls -d /share/pkg.8/*/*/install/*.log 2>/dev/null | wc -l); [ \"\$b\" -gt \"\$i\" ]"
assert_fail "module_check is documented and routed from step 9" "testing-and-promotion.md" \
  "grep -q 'module_check' '$INSREF/testing-and-promotion.md' && grep -q 'module_check' '$SKILLMD'"
assert_fail "the module_check exit-code gotcha is recorded" "testing-and-promotion.md" \
  "grep -q 'exit code is always' '$INSREF/testing-and-promotion.md'"
assert_fail "module_check resolves once rcstools is on MODULEPATH" "testing-and-promotion.md" \
  "bash -lc 'module use /share/module.8/rcstools; module load module_check >/dev/null 2>&1; [ -n \"\${SCC_MODULE_CHECK_DIR:-}\" ]'"
assert_fail "rule 1 requires a per-step References: declaration" "SKILL.md" \
  "grep -q 'must open with a .References:. line' '$SKILLMD' && grep -q 'only if you actually read it' '$SKILLMD'"
assert_fail "preconditions require declaring the install shape" "SKILL.md" \
  "grep -q 'Declare the install shape' '$SKILLMD'"
assert_fail "every shape in the routing table names a real reference" "SKILL.md" \
  "for f in install-styles containers-singularity language-ecosystems mpi-and-openmp gpu-and-cuda; do grep -q \"\$f.md\" '$SKILLMD' || exit 1; done"
assert_fail "SKILL.md requires an AI-ASSIST provenance line in notes.txt" "SKILL.md" \
  "grep -q 'AI-ASSIST:' '$SKILLMD' && grep -q 'INSTALLER:. stays the human' '$SKILLMD'"
assert_fail "the AI-ASSIST field is documented as non-newpkg" "notes-and-modulefile-template.md" \
  "grep -q 'AI-ASSIST' '$INSREF/notes-and-modulefile-template.md'"
assert_fail "scc-build.md states the CPU reaper threshold, not a paraphrase" "scc-build.md" \
  "grep -q 'requested cores + 1' '$AGENTMD' && grep -q '5 minutes' '$AGENTMD'"
assert_fail "scc-build.md requires cache redirection to \$TMPDIR" "scc-build.md" \
  "grep -q 'CONDA_PKGS_DIRS' '$AGENTMD' && grep -q 'PIP_CACHE_DIR' '$AGENTMD'"

# ---------------------------------------------------------------- Tier A: file reads
head2 "Tier A — site Lmod customizations (lmod.md)"
if [ -r "$SP" ]; then
  for fn in detect_simd get_java_opt detect_comp_cap is_ondemand; do
    assert_fail "site function registered: $fn" "lmod.md" \
      "grep -q 'sandbox_registration{ *$fn' '$SP'"
  done
  assert_fail "module loads are syslogged (LMODCOUNTER)" "lmod.md" "grep -q LMODCOUNTER '$SP'"
  assert_fail "detect_comp_cap falls back to 3.5 on K40m" "gpu-and-cuda.md" "grep -q '\"3.5\"' '$SP'"
  assert_warn "exactly 4 site functions registered" "lmod.md" \
    "[ \$(grep -c sandbox_registration '$SP') -eq 4 ]"
else
  skip "SitePackage.lua unreadable at \$LMOD_PKG" "lmod.md"
fi

head2 "Tier A — newpkg behaviour (newpkg.md)"
if [ -r "$NP" ]; then
  assert_fail "reads /usr/local/etc/distro for the OS tag" "newpkg.md" \
    "grep -q '/usr/local/etc/distro' '$NP'"
  assert_fail "alma8 maps to /share/pkg.8, falls back to pkg.7" "scc-environment.md" \
    "grep -qE 'alma8.*sharepkg=./share/pkg.8' '$NP'"
  assert_fail "warns when \$PWD is not the package root" "newpkg.md" \
    "grep -q 'We are not in' '$NP'"
  assert_fail "package dir created mode 775" "newpkg.md" "grep -q 'mkdir -m 775' '$NP'"
  assert_fail "version dir is a plain mkdir (mode comes from umask)" "scc-environment.md" \
    "grep -q 'mkdir \"\$package_name/\$package_version\"' '$NP' && ! grep -q 'mkdir -m.*package_version' '$NP'"
  assert_fail "apps group gets setgid on the package dir" "newpkg.md" \
    "grep -q 'chmod g+s' '$NP'"
  assert_fail "creates DIST/build/install/src/test" "newpkg.md" \
    "grep -q 'package_version)/DIST' '$NP' || grep -q 'mkdir .*DIST' '$NP'"
  assert_fail "PACKAGE_NAME uppercased, hyphens -> underscores" "lmod.md" \
    "grep -q \"PACKAGE_NAME=.*\\^\\^.*s/-/_/g\" '$NP'"
  assert_fail "keyword rewriting strips then re-prepends the OS tag" "newpkg.md" \
    "grep -q 'keyword_os' '$NP'"
  assert_fail "generates modulefile.lua (not .tcl)" "newpkg.md" \
    "grep -q 'modulefile.lua' '$NP'"
  assert_warn "12 selectable categories" "newpkg.md" \
    "[ \$(grep 'category_array=' '$NP' | grep -o '\"[a-z-]*\"' | wc -l) -eq 12 ]"
else
  skip "newpkg script unreadable (module load newpkg failed?)" "newpkg.md"
fi

head2 "Tier A — newpkg templates (notes-and-modulefile-template.md)"
if [ -d "$TPL" ]; then
  assert_fail "template_test.qsub takes the log path as \$1" "testing-and-promotion.md" \
    "grep -q 'LOG_FILE=\\\$1' '$TPL/template_test.qsub'"
  assert_fail "template_test.qsub prints the literal Passed" "testing-and-promotion.md" \
    "grep -q 'echo \"Passed\"' '$TPL/template_test.qsub'"
  assert_fail "template_test.qsub uses a login shell" "testing-and-promotion.md" \
    "head -1 '$TPL/template_test.qsub' | grep -q 'bash -l'"
  assert_fail "notes template carries the Singularity boilerplate" "notes-and-modulefile-template.md" \
    "grep -q 'If this is Singularity' '$TPL/template_notes.txt'"
  assert_fail "notes template declares the four path variables" "notes-and-modulefile-template.md" \
    "grep -q MODULE_DIR '$TPL/template_notes.txt' && grep -q INSTALL_DIR '$TPL/template_notes.txt' && grep -q SRC_DIR '$TPL/template_notes.txt' && grep -q BUILD_DIR '$TPL/template_notes.txt'"
  assert_fail "notes template has INSTALLER/INSTALLED header fields" "notes-and-modulefile-template.md" \
    "grep -q '^INSTALLER:' '$TPL/template_notes.txt' && grep -q '^INSTALLED:' '$TPL/template_notes.txt'"
  assert_fail "modulefile template leaves the description placeholder" "notes-and-modulefile-template.md" \
    "grep -q 'Place Long Description' '$TPL/template_modulefile.lua'"
  assert_fail "prereq guard branches on OnDemand hosts" "notes-and-modulefile-template.md" \
    "grep -q 'scc-ondemand' '$TPL/template_prereqblock.txt'"
  assert_warn "8 distinct SCC_<PKG>_* suffixes documented" "lmod.md" \
    "[ \$(grep -o 'SCC_[\$]{PACKAGE_NAME}_[A-Z]*' '$TPL/template_modulefile.lua' | sort -u | wc -l) -eq 8 ]"
  assert_warn "exactly 4 templates shipped" "newpkg.md" "[ \$(ls '$TPL' | wc -l) -eq 4 ]"
else
  skip "newpkg templates dir not found" "notes-and-modulefile-template.md"
fi

head2 "Tier A — GPU idle reaper (job-failures.md)"
if [ -r "$GPUREAP" ]; then
  assert_fail "idle threshold default is 2 hours" "job-failures.md" \
    "grep -qE 'my \\\$period *= *2' '$GPUREAP'"
  assert_fail "period is overridable with -p" "job-failures.md" "grep -q \"getopts('kvp\" '$GPUREAP'"
else
  skip "low_gpu_util_reaper.pl unreadable" "job-failures.md"
fi

head2 "Tier A — scc-singularity wrapper (containers-singularity.md)"
if [ -r "$SCCSING" ]; then
  assert_fail "binds /share" "containers-singularity.md" "grep -q '\"/share\"' '$SCCSING'"
  assert_fail "binds the SGE spool" "containers-singularity.md" "grep -q '/var/spool/sge' '$SCCSING'"
  assert_fail "/usr/local bind is conditional on --nolocal" "containers-singularity.md" \
    "grep -q 'nolocal' '$SCCSING' && grep -q '/usr/local' '$SCCSING'"
  for v in CUDA_VISIBLE_DEVICES DISPLAY NSLOTS TMPDIR USER VGL_DISPLAY; do
    assert_fail "forwards \$$v into the container" "containers-singularity.md" \
      "grep -q '$v' '$SCCSING'"
  done
  assert_fail "adds --nv when an nvidia device is present" "gpu-and-cuda.md" \
    "grep -q 'dev/nvidia' '$SCCSING'"
  assert_fail "myshell maps to the SGE login shell" "containers-singularity.md" \
    "grep -q 'etc/sge/shell' '$SCCSING'"
  # Read, never provoked: nothing after system() calls exit, so the status is discarded.
  assert_fail "container exit status is discarded (no exit after system())" "containers-singularity.md" \
    "awk '/system\\(/{f=1} f && /exit/{bad=1} END{exit bad}' '$SCCSING'"
else
  skip "scc-singularity unreadable" "containers-singularity.md"
fi

# ---------------------------------------------------------------- Tier B: config queries
head2 "Tier B — SGE complexes and queues (sge-job-settings.md)"
if command -v qconf >/dev/null 2>&1; then
  assert_fail "gpu_c is the shortcut for gpu_compute_capability" "gpu-and-cuda.md" \
    "qconf -sc | grep -qE '^gpu_compute_capability .* gpu_c '"
  for c in avx buyin cpu_arch mem_per_core gpus gpu_type gpu_memory h_rt; do
    assert_fail "complex '$c' is defined and requestable" "sge-job-settings.md" \
      "qconf -sc | grep -E \"^$c \" | grep -q YES"
  done
  assert_fail "omp parallel environments exist" "mpi-and-openmp.md" "qconf -spl | grep -q '^omp'"
  assert_fail "mpi parallel environments exist" "mpi-and-openmp.md" "qconf -spl | grep -q '^mpi'"
  assert_fail "resource quota sets are configured" "gpu-and-cuda.md" "qconf -srqs | grep -q limit"
  # replaced the hedge "-pub queues are typically capped at 12h" with a measurement
  assert_warn "nearly all -pub queues cap h_rt at 12:00:00 (was 98/100)" "sge-job-settings.md" \
    "n=0; t=0; for q in \$(qconf -sql | grep -- '-pub\$'); do c=\$(qconf -sq \"\$q\" 2>/dev/null | awk '/^h_rt/{print \$2}'); [ -z \"\$c\" ] && continue; t=\$((t+1)); [ \"\$c\" = '12:00:00' ] && n=\$((n+1)); done; [ \$t -gt 0 ] && [ \$(( n * 100 / t )) -ge 90 ]"
else
  skip "qconf not available" "sge-job-settings.md"
fi

head2 "Wiki pointers (the references name no wiki page or section)"
WIKI="${WIKI_DIR:-/projectnb/dvm-rcs/projects/git/software_installation.wiki}"
if [ -d "$WIKI/.git" ]; then
  assert_fail "the wiki index matches the clone (scripts/wiki-sync.sh index --check)" "wiki.md" \
    "'$REPO/scripts/wiki-sync.sh' index --check >/dev/null"
  assert_fail "the index lists every wiki page" "wiki.md" \
    "n=\$(ls '$WIKI'/*.md | wc -l); [ \$(grep -c '^## ' '$GENREF/wiki-index.md') -eq \$n ]"
  # A page name in a reference goes stale when the page is renamed. The index exists so
  # that no reference has to carry one.
  assert_fail "no reference or skill file names a wiki page" "references" \
    "( for f in '$WIKI'/*-*.md; do n=\$(basename \"\$f\" .md); if grep -rhF -e \"\$n\" '$GENREF' '$INSREF' '$SKILLMD' '$AGENTMD' --exclude=wiki-index.md | grep -vq 'software_installation/wiki/' ; then echo \"names a wiki page: \$n\" >&2; exit 1; fi; done )"
else
  skip "wiki clone not present at $WIKI" "wiki.md"
fi
assert_fail "SKILL.md stops when the wiki clone is missing and refreshes the index" "SKILL.md" \
  "grep -q 'wiki clone must exist' '$SKILLMD' && grep -q 'wiki-sync.sh info' '$SKILLMD' && grep -q 'index --check' '$SKILLMD'"

head2 "Tier B — Lmod configuration (lmod.md)"
assert_fail "rcstools is NOT on a fresh login shell's MODULEPATH" "lmod.md" \
  "! env -i bash -l -c 'echo \$MODULEPATH' | tr : '\n' | grep -q rcstools"
assert_fail "module.8/test is NOT on the default MODULEPATH" "lmod.md" \
  "! echo \"\$MODULEPATH\" | tr : '\n' | grep -q '^/share/module.8/test\$'"
assert_fail "module.8/hadoop is NOT on the default MODULEPATH" "lmod.md" \
  "! echo \"\$MODULEPATH\" | tr : '\n' | grep -q '^/share/module.8/hadoop\$'"
assert_fail "the staging tree directory exists" "testing-and-promotion.md" "[ -d /share/module.8/test ]"
assert_warn "module.8 has 14 category directories" "lmod.md" \
  "[ \$(ls /share/module.8 | wc -l) -eq 14 ]"

head2 "Tier B — filesystem and OS (scc-environment.md)"
assert_fail "distro reports alma8" "scc-environment.md" "[ \"\$(/usr/local/etc/distro)\" = alma8 ]"
assert_fail "the OS is AlmaLinux 8" "scc-environment.md" "grep -q 'VERSION_ID=\"8' /etc/os-release"
assert_fail "/share/pkg.8 exists" "scc-environment.md" "[ -d /share/pkg.8 ]"
assert_fail "/share/pkg.9 exists (AlmaLinux 9 test tree)" "scc-environment.md" "[ -d /share/pkg.9 ]"
assert_fail "prior-generation /share/pkg.7 still present" "scc-environment.md" "[ -d /share/pkg.7 ]"
assert_fail "palm/25.10 worked example intact" "scc-environment.md" \
  "[ -f /share/pkg.8/palm/25.10/notes.txt ] && [ -f /share/pkg.8/palm/25.10/modulefile.lua ]"
assert_fail "package dirs contain DIST/src/build/install/test" "scc-environment.md" \
  "for d in DIST src build install test; do [ -d /share/pkg.8/palm/25.10/\$d ] || exit 1; done"

head2 "Tier B — Python environments (language-ecosystems.md)"
CONDAPY=/share/pkg.8/miniconda/23.11.0/install/bin/python
assert_fail "a conda install's script shebang is its own install prefix" "language-ecosystems.md" \
  "head -1 /share/pkg.8/fsl/6.0.7.8/install/bin/2to3 | grep -qF '#!/share/pkg.8/fsl/6.0.7.8/install/'"
assert_fail "a venv install's script shebang is its own install prefix" "language-ecosystems.md" \
  "head -1 /share/pkg.8/boltz/0.4.1/install/boltz_env/bin/pip | grep -qF '#!/share/pkg.8/boltz/0.4.1/install/'"
if [ -x "$CONDAPY" ]; then
  assert_fail "user site is on by default and PYTHONNOUSERSITE=1 turns it off" "language-ecosystems.md" \
    "[ \"\$($CONDAPY -c 'import site; print(site.ENABLE_USER_SITE)')\" = True ] && [ \"\$(PYTHONNOUSERSITE=1 $CONDAPY -c 'import site; print(site.ENABLE_USER_SITE)')\" = False ]"
else
  skip "miniconda/23.11.0 python not found" "language-ecosystems.md"
fi

head2 "Tier B — documentation sources (job-failures.md)"
assert_fail "man accounting documents maxvmem" "job-failures.md" "man accounting 2>/dev/null | grep -q maxvmem"
assert_fail "man qacct does NOT document maxvmem" "job-failures.md" "! man qacct 2>/dev/null | grep -q maxvmem"
assert_fail "man qsub documents -pe" "sge-job-settings.md" "man qsub 2>/dev/null | grep -q ' -pe '"
assert_fail "module --help lists subcommands" "lmod.md" "module --help 2>&1 | grep -q avail"

head2 "Tier B — module prerequisite behaviour"
assert_fail "pkgautotest needs nextflow loaded first" "testing-and-promotion.md" \
  "bash -lc 'module purge >/dev/null 2>&1; module use /share/module.8/rcstools; module load pkgautotest >/dev/null 2>&1; [ -z \"\${SCC_PKGAUTOTEST_DIR:-}\" ]'"
assert_fail "pkgautotest resolves once nextflow is loaded" "testing-and-promotion.md" \
  "bash -lc 'module purge >/dev/null 2>&1; module load nextflow >/dev/null 2>&1; module use /share/module.8/rcstools; module load pkgautotest >/dev/null 2>&1; [ -n \"\${SCC_PKGAUTOTEST_DIR:-}\" ]'"
assert_fail "man mpirun needs the openmpi module loaded" "mpi-and-openmp.md" \
  "bash -lc 'module purge >/dev/null 2>&1; ! man -w mpirun >/dev/null 2>&1; module load openmpi >/dev/null 2>&1; man -w mpirun >/dev/null 2>&1'"

head2 "Tier B — scc-singularity generated command (containers-singularity.md)"
if command -v scc-singularity >/dev/null 2>&1; then
  PREVIEW=$(scc-singularity --scc-preview exec /nonexistent.sif true 2>&1 || true)
  NOLOCAL=$(scc-singularity --nolocal --scc-preview exec /nonexistent.sif true 2>&1 || true)
  PREVQ=$(scc-singularity --scc-preview exec /nonexistent.sif echo "a b" 2>&1 | head -1 || true)
  assert_fail "preview shows arguments unquoted (quotes are lost)" "containers-singularity.md" \
    "grep -qE 'sif echo a b *\$' <<< \"\$PREVQ\""
  assert_fail "--scc-preview does not execute" "containers-singularity.md" \
    "grep -q 'not executed' <<< \"\$PREVIEW\""
  assert_fail "generated command binds /share" "containers-singularity.md" \
    "grep -q -- '-B /share' <<< \"\$PREVIEW\""
  assert_fail "generated command adds -e by default" "containers-singularity.md" \
    "grep -q -- ' -e ' <<< \"\$PREVIEW\""
  assert_fail "--nolocal drops the /usr/local bind" "containers-singularity.md" \
    "! grep -q -- '-B /usr/local' <<< \"\$NOLOCAL\""
  assert_fail "default run keeps the /usr/local bind" "containers-singularity.md" \
    "grep -q -- '-B /usr/local' <<< \"\$PREVIEW\""
else
  skip "scc-singularity not on PATH" "containers-singularity.md"
fi

head2 "Tier B — h_rt: submission default vs queue cap (sge-job-settings.md)"
if command -v qconf >/dev/null 2>&1; then
  echo "  ${B}note${N} 12h is the *submission* default; queues cap h_rt independently:"
  for q in $(qconf -sql 2>/dev/null | head -6); do
    cap=$(qconf -sq "$q" 2>/dev/null | awk '/^h_rt/{print $2}')
    [ -n "$cap" ] && printf '        %-16s h_rt cap %s\n' "$q" "$cap"
  done
fi

# ---------------------------------------------------------------- Tier C: corpus (opt-in)
head2 "Tier C — corpus frequency bands (install-styles.md)"
if [ "$CORPUS" = 1 ]; then
  cd /share/pkg.8 || exit 1
  tot=$(ls */*/notes.txt 2>/dev/null | wc -l)
  band() { # band <label> <matches> <low> <high>   -> WARN if outside 1-in-[low..high]
    local l=$1 m=$2 lo=$3 hi=$4 r=0
    [ "$m" -gt 0 ] && r=$(( tot / m ))
    assert_warn "$l: ~1 in $r (expected 1 in $lo..$hi)" "install-styles.md" \
      "[ $r -ge $lo ] && [ $r -le $hi ]"
  }
  echo "  ${B}corpus size: $tot notes.txt${N}"
  band "cmake"       "$(grep -lIi  'cmake'                */*/notes.txt 2>/dev/null | wc -l)" 3  8
  band "autotools"   "$(grep -lIiE 'configure --prefix'   */*/notes.txt 2>/dev/null | wc -l)" 5 10
  band "pip"         "$(grep -lIi  'pip install'          */*/notes.txt 2>/dev/null | wc -l)" 7 14
  band "singularity" "$(grep -lIiE 'singularity (build|pull|exec|run|shell)|scc-singularity' */*/notes.txt 2>/dev/null | wc -l)" 8 18
  band "venv"        "$(grep -lIiE 'python3? -m venv|virtualenv ' */*/notes.txt 2>/dev/null | wc -l)" 14 30
  band "cuda"        "$(grep -lIiE 'module load cuda|--nv ' */*/notes.txt 2>/dev/null | wc -l)" 20 45
  band "conda"       "$(grep -lIi  'conda create'         */*/notes.txt 2>/dev/null | wc -l)" 30 80
  assert_fail "the Singularity boilerplate inflates a naive grep" "notes-and-modulefile-template.md" \
    "[ \$(grep -lIi singularity */*/notes.txt | wc -l) -gt \$(( \$(grep -lIiE 'singularity (build|pull|exec|run|shell)|scc-singularity' */*/notes.txt | wc -l) * 3 )) ]"

  # Quantities that replaced a vague hedge — if these drift, the wording needs a refresh.
  mtot=$(ls */*/modulefile.lua 2>/dev/null | wc -l)
  assert_warn "SCC_*_LICENSE: most setters repoint it (was 331/534)" "lmod.md" \
    "[ \$(grep -hI 'setenv(\"SCC_.*_LICENSE\"' */*/modulefile.lua | grep -vc '\"license\"') -gt \$(( \$(grep -lI 'setenv(\"SCC_.*_LICENSE\"' */*/modulefile.lua | wc -l) / 2 )) ]"
  assert_warn "install/license almost never exists (was 5/$mtot)" "notes-and-modulefile-template.md" \
    "[ \$(ls -d */*/install/license 2>/dev/null | wc -l) -lt 30 ]"
  assert_warn "SCC_<PKG>_DIR split is near 50/50 (was 298/$mtot)" "testing-and-promotion.md" \
    "[ \$(grep -hI 'base = pathJoin(base,\"install\")' */*/modulefile.lua | wc -l) -gt \$(( mtot * 35 / 100 )) ] && [ \$(grep -hI 'base = pathJoin(base,\"install\")' */*/modulefile.lua | wc -l) -lt \$(( mtot * 70 / 100 )) ]"
  assert_warn "SCC_OPENMPI_* used by a minority of MPI builds (was 14/37)" "mpi-and-openmp.md" \
    "[ \$(grep -lI 'SCC_OPENMPI_' */*/notes.txt | wc -l) -lt \$(grep -lI 'module load openmpi' */*/notes.txt | wc -l) ]"
  # the boilerplate is NOT in every notes.txt — installers delete it (was 342/546)
  assert_warn "Singularity boilerplate present in most, not all, notes (was 342)" "notes-and-modulefile-template.md" \
    "b=\$(grep -lI 'If this is Singularity container install see' */*/notes.txt | wc -l); [ \$b -gt \$(( tot / 2 )) ] && [ \$b -lt \$tot ]"
  assert_warn "naive singularity grep overstates by 5-12x (was ~8x)" "containers-singularity.md" \
    "n=\$(grep -lIi singularity */*/notes.txt | wc -l); r=\$(grep -lIiE 'singularity (build|pull|exec|run|shell)|scc-singularity' */*/notes.txt | wc -l); [ \$(( n / r )) -ge 5 ] && [ \$(( n / r )) -le 12 ]"
  cd - >/dev/null || true
else
  skip "corpus greps not requested (use --corpus)" "install-styles.md"
fi

# ---------------------------------------------------------------- test-case leakage
# A reference that names a test case's package/version hands the agent the answer the
# jail is blinding. verify-jail.sh checks this too, but only for the ONE case being
# launched and only at run time -- which is how an `anvio/9` citation survived two
# scored anvio runs. This checks EVERY case, every time the suite runs.
#
# Citing specific installs is otherwise encouraged: worked examples are the evidence
# behind a claim. The rule is narrow -- do not name a package that is a current case;
# teach the search that finds it instead.
# ---------------------------------------------------------------- duplication
# A measured quantity restated in two files drifts: only one of them gets re-verified.
# lmod.md's "installed is not the same as available" count was copied into SKILL.md,
# and SKILL.md is the file the agent always reads -- so lmod.md was never opened, was
# cited from memory in three step plans, and would have gone stale unnoticed.
#
# Rule: SKILL.md carries the imperative, the reference carries the number. The reaper
# threshold is the deliberate exception -- scc-build.md restates it because the
# sub-agent runs the build with no reference context (asserted separately above).
head2 "duplication — measured figures live in exactly one file"
assert_fail "SKILL.md does not restate the unpublished-install count" "SKILL.md" \
  "! grep -qE '[0-9]+ of [0-9]+ (version|installed)' '$SKILLMD'"
assert_fail "reaper formula only in job-failures.md and scc-build.md" "job-failures.md" \
  "[ \$(grep -rl 'cores *+ *1' '$GENREF' '$INSREF' '$SKILLMD' '$AGENTMD' | wc -l) -eq 2 ]"

head2 "test-case leakage — references must not name a case's pkg/version"
if compgen -G "$REPO/tests/cases/*.env" >/dev/null 2>&1; then
  for cf in "$REPO"/tests/cases/*.env; do
    cpkg=$(sed -n 's/^PKG=//p' "$cf" | head -1)
    cver=$(sed -n 's/^VER=//p' "$cf" | head -1)
    [ -n "$cpkg" ] && [ -n "$cver" ] || continue
    assert_fail "no reference names $cpkg/$cver" "$(basename "$cf")" \
      "! grep -rqF -- '$cpkg/$cver' '$GENREF' '$INSREF' '$SKILLMD'"
  done
else
  skip "no case files found" "tests/cases"
fi

# ---------------------------------------------------------------- upstream recipes
# The URLs in upstream-recipes.md are the one part of the reference set that lives
# outside this cluster, so it is the one part that can rot without anything here
# changing. conda-forge's meta.yaml -> recipe.yaml migration is already in flight and
# broke a hardcoded URL in the tool this reference was modelled on; these assertions
# are what catch the next such move.
if [ "$NET" = 1 ]; then
  head2 "upstream recipe endpoints (--net)"
  SPACK=https://raw.githubusercontent.com/spack/spack-packages/develop/repos/spack_repo/builtin/packages
  CF=https://raw.githubusercontent.com/conda-forge
  BIOC=https://raw.githubusercontent.com/bioconda/bioconda-recipes/master/recipes

  assert_fail "spack-packages serves a package.py" "upstream-recipes.md" \
    "[ \"\$(http $SPACK/gdal/package.py)\" = 200 ]"
  # The reference tells the agent NOT to use the old in-tree path. If that path ever
  # works again the reference is wrong, so assert the claim, not just the replacement.
  assert_fail "old in-tree spack path is still dead" "upstream-recipes.md" \
    "[ \"\$(http https://raw.githubusercontent.com/spack/spack/develop/var/spack/repos/builtin/packages/gdal/package.py)\" != 200 ]"
  # Both conda-forge formats must be tried: these two packages disagree about which
  # one they use, which is precisely why the reference says a 404 is not "no recipe".
  assert_fail "conda-forge gdal uses recipe.yaml" "upstream-recipes.md" \
    "[ \"\$(http $CF/gdal-feedstock/main/recipe/recipe.yaml)\" = 200 ]"
  assert_fail "conda-forge guile uses meta.yaml"  "upstream-recipes.md" \
    "[ \"\$(http $CF/guile-feedstock/main/recipe/meta.yaml)\" = 200 ]"
  assert_fail "bioconda serves samtools"          "upstream-recipes.md" \
    "[ \"\$(http $BIOC/samtools/meta.yaml)\" = 200 ]"
  # ...and the reason bioconda is listed at all: life-sciences packages are not in
  # conda-forge. If samtools ever appears there this claim needs rewording.
  assert_warn "samtools absent from conda-forge"  "upstream-recipes.md" \
    "[ \"\$(http $CF/samtools-feedstock/main/recipe/meta.yaml)\" != 200 ]"

  # The changelog recipe is worked through GDAL's NEWS.md AT THE TAG. Fetching the
  # default branch instead would silently describe a different version, so the tag is
  # part of the claim. The awk bound is checked on the real file, not asserted in prose:
  # if upstream restyles its headings the span collapses and this fires.
  GNEWS=https://raw.githubusercontent.com/OSGeo/gdal/v3.11.5/NEWS.md
  assert_fail "gdal NEWS.md fetchable at the release tag" "upstream-recipes.md" \
    "[ \"\$(http $GNEWS)\" = 200 ]"
  assert_warn "changelog span 3.11.5->3.10.2 stays a small slice" "upstream-recipes.md" \
    "t=\$(curl -sL --max-time 20 $GNEWS); a=\$(printf '%s' \"\$t\" | wc -l); \
     b=\$(printf '%s' \"\$t\" | awk '/^# GDAL\/OGR 3\.11\.5/,/^# GDAL\/OGR 3\.10\.2/' | wc -l); \
     [ \$b -gt 100 ] && [ \$b -lt \$(( a / 4 )) ]"
else
  skip "recipe endpoints not requested (use --net)" "upstream-recipes.md"
fi

# ---------------------------------------------------------------- unverifiable
head2 "DOC-SOURCED — true but NOT machine-verifiable here"
cat <<'EOF'
  These claims rest on BU documentation and the RCS wiki only. /usr/local/etc/pr1.x is an
  ELF binary, so its thresholds cannot be read; and verifying any of them empirically would
  mean provoking a system daemon. They are listed so the suite's blind spots are visible.

    - login-node reaper: >15 min CPU AND >25% of process lifetime   (job-failures.md)
    - CPU-limit reaper:  Rate(%) > (cores+1)*100, after >=5 min     (job-failures.md)
    - OOM killer behaviour on a shared node                         (job-failures.md)
    - h_rt submission default of 12 hours                           (sge-job-settings.md)
    - GPU exclusive-process mode / COMPUTE_MODE=Default             (gpu-and-cuda.md)
    - "no suitable queues" as the *effect* of the -pub cap          (job-failures.md)
      (the cap itself IS verified above: 98 of 100 -pub queues at 12:00:00)
    - everything in rcs-conventions.md (practice, not fact)
EOF

# ---------------------------------------------------------------- summary
echo
echo "------------------------------------------------------------------"
printf 'ok %s   WARN %s   FAIL %s   skip %s\n' "$npass" "$nwarn" "$nfail" "$nskip"
if [ "$nfail" -gt 0 ]; then
  echo "${R}FAIL${N}: a structural claim no longer holds — fix the reference, or the check."
  echo "Triage each one as doc-bug vs test-bug before trusting the result."
  exit 1
fi
[ "$nwarn" -gt 0 ] && echo "${Y}WARN${N}: a quantity drifted. Legitimate change, but the wording may want a refresh."
echo "${G}All structural checks passed.${N}"
exit 0
