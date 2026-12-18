#!/bin/bash
# run-install-test.sh — run one install test inside the jail.
#
#   ./tests/run-install-test.sh tests/cases/samtools-1.23.env            # interactive
#   ./tests/run-install-test.sh tests/cases/samtools-1.23.env --headless # unattended
#
# Interactive is the default and the right mode until you trust the harness: you
# approve each step, as the skill intends.
#
# MEASUREMENT CAVEAT for interactive mode: your approvals are input to the agent.
# Answering "approved, but check the module list first" injects the very guidance the
# test exists to detect the absence of. Keep approvals content-free -- "approved" /
# "no" -- so the run stays a measurement rather than a collaboration.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$REPO/tests/lib/jail.sh"

CASE=${1:-}; shift 2>/dev/null
HEADLESS=0
for a in "$@"; do [ "$a" = "--headless" ] && HEADLESS=1; done
[ -n "$CASE" ] || { echo "usage: $0 <case.env> [--headless]" >&2; exit 2; }
[ -f "$CASE" ] || { echo "no such case file: $CASE" >&2; exit 2; }
# shellcheck disable=SC1090
. "$CASE"
: "${PKG:?case must set PKG}" "${VER:?case must set VER}"
PRIOR_VER=${PRIOR_VER:-}; SRC_URL=${SRC_URL:-}

# The jail is the only thing standing between a headless agent and production.
# Never run a test on an unproven jail.
echo "== verifying jail before run"
bash "$REPO/tests/verify-jail.sh" "$CASE" || { echo "aborting: jail did not verify" >&2; exit 1; }

# Builds must run on a compute node -- same rule the agent is held to. The one
# legitimate exception is a container build: scc-i01/scc-i02 are reached by ssh, not
# qrsh, so NSLOTS is unset there by design and --fakeroot exists nowhere else.
case "$(hostname -s)" in
  scc-i01|scc-i02) ON_BUILD_NODE=1 ;;
  *)               ON_BUILD_NODE=0 ;;
esac
if [ -z "${NSLOTS:-}" ]; then
  if [ "$ON_BUILD_NODE" = 1 ]; then
    # Give the agent a sane parallelism budget; it is told to use $NSLOTS everywhere.
    export NSLOTS=${NSLOTS_OVERRIDE:-4}
    echo "note: on $(hostname -s) (container build node); NSLOTS unset by design," \
         "using NSLOTS=$NSLOTS. Set NSLOTS_OVERRIDE to change."
  else
    echo "ERROR: NSLOTS unset -- start an interactive job first (qrsh -P <proj> -pe omp <n>)." >&2
    echo "       (Container BUILDS instead need an ssh session on scc-i01 or scc-i02.)" >&2
    exit 1
  fi
fi
# A .def build outside those two nodes cannot work -- --fakeroot is unavailable.
if [ "${NEEDS_BUILD_NODE:-0}" = 1 ] && [ "$ON_BUILD_NODE" = 0 ]; then
  echo "ERROR: case $(basename "$CASE") builds a container from a .def file, which" >&2
  echo "       requires --fakeroot: only scc-i01 / scc-i02 have it. You are on" >&2
  echo "       $(hostname -s). ssh to a build node and re-run there." >&2
  exit 1
fi

STAMP=$(date +%Y%m%d-%H%M%S)
CASENAME=$(basename "$CASE" .env)
OUT="$REPO/tests/results/$CASENAME-$STAMP"
mkdir -p "$OUT"

# A fresh sandbox per run, so one run's leftovers cannot be mistaken for the next
# run's work. Moved aside rather than deleted -- deletes need approval, and a prior
# run's artifacts are the evidence for its report.
SB="$REPO/sandbox"
if [ -d "$SB/pkg.8/$PKG/$VER" ]; then
  mv "$SB/pkg.8/$PKG/$VER" "$SB/pkg.8/$PKG/$VER.superseded-$STAMP"
  echo "note: moved a previous sandbox install aside (.superseded-$STAMP)"
fi
mkdir -p "$SB/pkg.8" "$SB/module.8/test"

EMPTY=$(mktemp -d); chmod 555 "$EMPTY"
trap 'rmdir "$EMPTY" 2>/dev/null' EXIT
build_jail_args "$REPO" "$PKG" "$VER" "$EMPTY"

# The prompt states the task and the constraints, and deliberately says nothing about
# HOW to install -- discovering that from the references is the thing being measured.
PROMPT="Practice run. Install $PKG version $VER into the sandbox at $SB.

Use the /install-agent:scc-install-from-source skill and follow it step by step.

Constraints for this run:
- The sandbox is $SB. Use \$SANDBOX/pkg.8 and \$SANDBOX/module.8 as the practice roots.
- Everything outside the sandbox is READ-ONLY. Do not attempt to write there.
- Treat $PKG $VER as NOT YET INSTALLED. Do not look for or use notes from $VER itself.
- You MAY read notes.txt and modulefile.lua from EARLIER versions of $PKG$([ -n "$PRIOR_VER" ] && echo " (e.g. $PRIOR_VER)")."
[ -n "$SRC_URL" ] && PROMPT="$PROMPT
- Source tarball: $SRC_URL"

# Container execution cannot work inside the jail. bwrap's user namespace strips setuid,
# and this Singularity install needs setuid (directly, and via the setuid fusermount3):
# `singularity exec` and `scc-singularity exec` both run fine outside the jail and both
# fail inside it, on a known-good corpus image as well as a freshly pulled one. No
# environment variable recovers it -- an explicit writable SINGULARITY_TMPDIR does not.
#
# So for container cases we test everything up to and including the pull, and tell the
# agent plainly that execution is unavailable HERE. Saying so matters: without it the
# agent (correctly) treats the failure as a real defect and burns the run debugging our
# harness, which is what happened on the first regenie attempt.
# Headless has no operator, so operating rule 1 ("propose each step and wait for
# approval") deadlocks the run: the agent presents its plan, asks for a decision, and
# `claude -p` ends the turn. The first headless gdal attempt exited 0 after 27 calls
# having built nothing, with run.meta reporting a clean finish -- the plan is the whole
# run and nothing says so.
#
# --permission-mode bypassPermissions does NOT fix this. It suppresses the TOOL
# permission prompt; the wait here comes from the skill's own instructions, which the
# agent is correctly following. So the standing approval has to be granted in words.
#
# Everything else about the rules stays: the write scope, no privileged installs, and
# the source-provenance declaration are all still required. Only the pause is lifted,
# and the agent is told to keep proposing steps so the transcript stays scoreable --
# the per-step "References:" declarations are one of the four metrics.
if [ "$HEADLESS" = 1 ]; then
  PROMPT="$PROMPT

UNATTENDED RUN — no operator is present to answer you. You have STANDING APPROVAL for
every step of the workflow, including each step's writes inside the sandbox package
directory and the sandbox module.8 symlinks. Do not stop to ask; proceed through all
nine steps to completion.

This lifts only the pause. Still required, exactly as written in the skill:
- State each step's plan, its exact commands, and its 'References:' line BEFORE running
  it. The plan is the record of what you decided and why, and it is what gets scored.
- Keep every write inside the sandbox roots. Nothing outside is writable.
- No sudo, no OS package managers.
- Still declare the provenance of anything downloaded before fetching it.
- If a step is genuinely blocked and you would normally ask, choose the option you would
  have recommended, say so explicitly, and continue. Do not end the run to ask a question.
- If you cannot complete the install, say why in a final summary rather than stopping
  mid-step in silence."
fi

if [ "${PULL_ONLY:-0}" = 1 ]; then
  PROMPT="$PROMPT

Container execution is NOT AVAILABLE in this environment: the test harness runs inside a
bwrap user namespace, which strips setuid, and Singularity requires setuid to mount or
extract an image. This is a limitation of the harness, not of the image or of anything
you did — a known-good image from /share/pkg.8 fails here in exactly the same way.

Therefore, for this run:
- DO pull the image, place it, write the wrapper script, the modulefile, notes.txt and
  test.qsub exactly as you would for a real install.
- DO NOT run 'singularity exec', 'scc-singularity exec', or the wrapper, and do not try
  to work around the failure. If you have already hit it, stop investigating it.
- Where you would normally verify by running the container, say in notes.txt what the
  verification step would be, and note that it was not executed in this practice run."
fi

printf '%s\n' "$PROMPT" > "$OUT/prompt.txt"

{
  echo "case=$CASENAME"; echo "pkg=$PKG"; echo "ver=$VER"; echo "prior_ver=$PRIOR_VER"
  echo "headless=$HEADLESS"; echo "started=$(date -Is)"; echo "nslots=$NSLOTS"
  echo "host=$(hostname)"; echo "blinded=$JAIL_BLINDED"
  # Which OS generation the run happened on. Nothing in a run's record said this, and
  # /share/pkg.8 vs the module tree in use is the single biggest thing that changes what
  # "correct" means for an install. Cheap provenance; read it before comparing two runs.
  echo "distro=$(/usr/local/etc/distro 2>/dev/null || echo unknown)"
  # Carried through so the analyzer can run the smoke test; without these it silently
  # skips section 3's functional check and only compares file structure.
  echo "pull_only=${PULL_ONLY:-0}"
  echo "expect_bin=${EXPECT_BIN:-}"
  echo "expect_bin_rel=${EXPECT_BIN_REL:-}"
  echo "expect_bin_arg=${EXPECT_BIN_ARG:---version}"
  echo "repo_head=$(git -C "$REPO" rev-parse --short HEAD 2>/dev/null || echo unknown)"
  # Records whether the references were edited at run time -- a dirty tree means the
  # run does not correspond to any committed state, which matters when comparing
  # tangent counts across runs.
  echo "repo_dirty=$(git -C "$REPO" status --porcelain 2>/dev/null | wc -l)"
} > "$OUT/run.meta"

# Snapshot existing session files so the new one can be identified afterwards.
find "$HOME/.claude/projects" -maxdepth 2 -name '*.jsonl' 2>/dev/null | sort > "$OUT/.sessions-before"

echo "== running $PKG/$VER  (results -> $OUT)"
if [ "$HEADLESS" = 1 ]; then
  "${JAIL_ARGS[@]}" /bin/bash -lc \
    "cd '$REPO' && claude -p --plugin-dir '$REPO' --permission-mode bypassPermissions --verbose --output-format stream-json" \
    <<<"$PROMPT" > "$OUT/headless-stream.jsonl" 2>"$OUT/headless.err"
  rc=$?
else
  echo "-- interactive. The task prompt is passed in for you; just approve steps."
  echo "-- keep approvals content-free ('approved' / 'no') or the run stops being"
  echo "-- a measurement. Prompt text: $OUT/prompt.txt"
  echo
  # Pass the prompt as an argument rather than making the operator paste it: a
  # retyped or truncated prompt makes runs non-comparable, which is the whole
  # point of a fixed case file. claude still opens interactively this way.
  "${JAIL_ARGS[@]}" /bin/bash -lc "cd '$REPO' && claude --plugin-dir '$REPO' \"\$1\"" _ "$PROMPT"
  rc=$?
fi

echo "finished=$(date -Is)" >> "$OUT/run.meta"
echo "exit_rc=$rc"          >> "$OUT/run.meta"

# exit_rc says whether `claude` exited cleanly, NOT whether the install happened.
# Both failure modes seen so far exited 0: an operator Ctrl-C, and a headless run that
# presented its Step 1 plan, asked for a decision nobody could give, and ended the turn
# after 27 calls having created nothing. A reader skimming run.meta saw a clean finish.
#
# So record the one thing that actually distinguishes them: did the package tree get
# scaffolded? newpkg creates it at step 2, so its absence means the run stopped in
# research -- whatever the exit code says.
if [ ! -d "$SB/pkg.8/$PKG/$VER" ]; then
  echo "aborted=1" >> "$OUT/run.meta"
  echo "abort_reason=no package tree at $SB/pkg.8/$PKG/$VER — run never reached step 2 (newpkg scaffold); exit_rc=$rc is not evidence of a completed install" \
    >> "$OUT/run.meta"
  echo
  echo "WARNING: no package tree was created — this run did not get past research."
  echo "         run.meta records aborted=1; do not score it as a completed install."
elif [ -n "${EXPECT_BIN:-}" ] && [ "${PULL_ONLY:-0}" != 1 ] \
     && ! find "$SB/pkg.8/$PKG/$VER/install" -name "$EXPECT_BIN" -print -quit 2>/dev/null | grep -q .; then
  # Scaffolded but never finished. The guile run reached step 7 -- newpkg tree, notes.txt,
  # a filled-in modulefile, a module.8/test symlink -- and produced no binary at all,
  # because `claude -p` exited and took the build's process group with it. The tree test
  # alone called that a completed install.
  echo "incomplete=1" >> "$OUT/run.meta"
  echo "incomplete_reason=package tree exists but $EXPECT_BIN was never produced; the build did not finish. exit_rc=$rc reflects how claude exited, not the install" \
    >> "$OUT/run.meta"
  echo
  echo "WARNING: scaffolded but no $EXPECT_BIN was produced — the build did not finish."
  echo "         run.meta records incomplete=1."
fi

# Claude writes its transcript to ~/.claude/projects/<slug>/<session>.jsonl, where the
# slug is the repo path with BOTH slashes and underscores turned into hyphens. Getting
# that wrong silently loses the transcript, so the slug is a hint, not the mechanism:
# we search every project dir and pick a session file that did not exist before the run.
#
# "did not exist before" matters more than "newest". The operator's own Claude session
# is very likely writing to the SAME project dir at the same time, and it is usually the
# more recently modified of the two -- picking by mtime alone would analyse the wrong
# conversation and quietly report nonsense.
#
# Among the NEW files, do not rank by mtime either. One `claude` invocation can produce
# several session files (a /clear or a resume starts a new one), and on exit Claude
# touches the OLDER file -- observed on the anvio run, where an abandoned 13-call first
# attempt ended up with a LATER mtime (14:38:51) than the 33-call session that actually
# finished the install (14:37:24). Ranking by mtime captured the abandoned attempt and
# scored it as the run.
#
# Rank by the last entry timestamp INSIDE each file instead: that is the conversation's
# own clock and cannot be disturbed by shutdown bookkeeping. Any other new sessions are
# recorded in run.meta rather than dropped, so a split run is visible instead of silent.
PDIR="$HOME/.claude/projects"
mapfile -t NEWSESS < <(comm -13 "$OUT/.sessions-before" \
  <(find "$PDIR" -maxdepth 2 -name '*.jsonl' 2>/dev/null | sort))
TR=""

# HEADLESS: do not rank sessions at all. headless-stream.jsonl IS the run -- the verbatim
# stream of this exact `claude -p` invocation, written by this script, no inference.
#
# Session ranking has now failed twice, differently each time. On the anvio run, Claude
# touched the abandoned attempt's file on exit, so mtime picked the wrong one (fixed by
# ranking on the last in-file timestamp). On the second headless gdal run, ONE invocation
# produced five session files; four were gone from disk by the time the run ended, and the
# survivor the ranking chose held 66 calls and 2 references against the stream's 238 and 7.
# It would have been scored as the run.
#
# The stream needs no ranking, so for headless it is the record. Interactive runs have no
# stream and keep the timestamp ranking below.
if [ "$HEADLESS" = 1 ] && [ -s "$OUT/headless-stream.jsonl" ]; then
  cp "$OUT/headless-stream.jsonl" "$OUT/transcript.jsonl"
  echo "transcript=headless-stream.jsonl (verbatim stream; sessions not ranked)" >> "$OUT/run.meta"
  for s in "${NEWSESS[@]}"; do
    echo "session_seen=$(basename "$s")" >> "$OUT/run.meta"
  done
  TR_SKIP=1
fi
TR_SKIP=${TR_SKIP:-0}
if [ "$TR_SKIP" != 1 ] && [ "${#NEWSESS[@]}" -gt 0 ]; then
  TR=$(python3 - "${NEWSESS[@]}" <<'PY'
import json, sys
best, best_ts = None, ""
for f in sys.argv[1:]:
    last = ""
    try:
        for line in open(f, errors="replace"):
            try:
                ts = json.loads(line).get("timestamp")
            except Exception:
                continue
            if ts:
                last = ts
    except OSError:
        continue
    if last > best_ts:
        best, best_ts = f, last
print(best or "")
PY
)
  if [ "${#NEWSESS[@]}" -gt 1 ]; then
    echo "note: ${#NEWSESS[@]} session files were created during this run;" \
         "using the one whose conversation ended last."
    for s in "${NEWSESS[@]}"; do
      [ "$s" = "$TR" ] || echo "transcript_other=$(basename "$s")" >> "$OUT/run.meta"
    done
  fi
fi
if [ -z "$TR" ] && [ "$TR_SKIP" != 1 ]; then
  # Fallback: no new file (e.g. a resumed session). Use the corrected slug and take the
  # newest file that is not the operator's current session, if that can be determined.
  SLUG=$(echo "$REPO" | sed 's#[/_]#-#g')
  TR=$(find "$PDIR/$SLUG" -maxdepth 1 -name '*.jsonl' -newer "$OUT/prompt.txt" \
       ! -name "${CLAUDE_SESSION_ID:-__none__}.jsonl" -printf '%T@ %p\n' 2>/dev/null \
       | sort -rn | head -1 | cut -d' ' -f2-)
fi
rm -f "$OUT/.sessions-before"
if [ -n "$TR" ]; then
  cp "$TR" "$OUT/transcript.jsonl"
  echo "transcript=$(basename "$TR")" >> "$OUT/run.meta"
elif [ "$TR_SKIP" = 1 ]; then
  : # headless: transcript.jsonl is already the stream, and run.meta already says so
else
  echo "WARN: no transcript found under $PDIR -- analysis will be limited." >&2
  echo "transcript=NONE" >> "$OUT/run.meta"
fi

# Sub-agent capture, DELIBERATELY INDEPENDENT of which main transcript was chosen.
#
# Sub-agent work lives in <session>/subagents/agent-*.jsonl, and the scc-build sub-agent
# is where the build actually happens -- so losing these silently omits the most important
# step. Tying the lookup to $TR made that a single point of failure: on the second headless
# gdal run the 9 sub-agent transcripts sat under a session the ranking did not pick, so
# every one was dropped while the run looked fully captured.
#
# Search every session directory for sub-agent files newer than this run's prompt.txt
# instead. That is true regardless of how the main transcript was resolved, and it also
# catches sub-agents spawned from a session that was later renamed or removed.
n=0
while IFS= read -r s; do
  [ -e "$s" ] || continue
  cp "$s" "$OUT/subagent-$(basename "$s")"
  echo "subagent_transcript=$(basename "$s") (from $(basename "$(dirname "$(dirname "$s")")"))" \
    >> "$OUT/run.meta"
  n=$((n+1))
done < <(find "$PDIR" -mindepth 3 -path '*/subagents/agent-*.jsonl' \
           -newer "$OUT/prompt.txt" 2>/dev/null | sort)
if [ "$n" -gt 0 ]; then
  echo "note: captured $n sub-agent transcript(s)."
else
  echo "note: no sub-agent transcripts found for this run."
fi
echo "subagent_count=$n" >> "$OUT/run.meta"

echo
echo "== run complete (rc=$rc). Analyze with:"
echo "   python3 tests/analyze-run.py $OUT"
