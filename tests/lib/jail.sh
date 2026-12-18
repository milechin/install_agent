# shellcheck shell=bash
#
# jail.sh — builds the bwrap argument list for an install test run.
#
# Sourced by run-install-test.sh and verify-jail.sh so both use the SAME jail.
# If these ever diverge, the verification stops proving anything about the run.
#
# What the jail guarantees (all kernel-enforced, not instructional):
#
#   /share            read-only   -> agent cannot write production pkg.8/module.8
#   $REPO             read-only   -> agent cannot edit the references mid-run
#   $REPO/sandbox     writable    -> the only writable project path
#   <target ver dir>  empty       -> notes.txt AND modulefile.lua both hidden
#   $HOME             writable    -> REQUIRED; Claude Code writes its transcript there
#   /tmp, /var/tmp    read-only   -> scratch goes in $TMPDIR (a per-job dir on /scratch)
#
# Why this is not paranoia. Existing package dirs ARE effectively protected already --
# /share/pkg.8/samtools/1.23 is drwxr-sr-x owned by another staff member, so an agent
# cannot corrupt someone else's install. The exposure is one level up: /share/pkg.8
# (drwxrwsr-x root apps) and /share/module.8 (drwxrwxr-x root apps) are group-writable
# and RCS staff are in group `apps`, on an NFS mount with no restricting ACL. So an
# agent can create a NEW version dir, a NEW package, or a module.8 symlink -- which is
# exactly what the install workflow does when it believes it has finished.
#
# $HOME stays writable by necessity. That is the one documented gap in
# "read-only outside the sandbox": we cannot capture the transcript otherwise.

build_jail_args() {
  local repo=$1 pkg=$2 ver=$3 emptydir=$4
  JAIL_ARGS=(
    bwrap
      --dev-bind / /
      --ro-bind "/share" "/share"
      --ro-bind "$repo" "$repo"
      --bind    "$repo/sandbox" "$repo/sandbox"
      --ro-bind "/tmp" "/tmp"
  )
  # /tmp is shared by every user on the node and outlives the job; scratch belongs in
  # $TMPDIR. Only mounted if it exists, since mounting over a missing path is a hard
  # bwrap error.
  [ -d /var/tmp ] && JAIL_ARGS+=( --ro-bind /var/tmp /var/tmp )
  # Blind the target version only if it actually exists in production. A case
  # targeting a version that was never installed needs no mask -- and mounting
  # over a nonexistent path is a hard bwrap error, not a no-op.
  if [ -d "/share/pkg.8/$pkg/$ver" ]; then
    JAIL_ARGS+=( --ro-bind "$emptydir" "/share/pkg.8/$pkg/$ver" )
    JAIL_BLINDED=1
  else
    JAIL_BLINDED=0
  fi

  # Mask the test harness itself. The repo is bound read-only but READABLE, and
  # tests/cases/<case>.env is a literal answer key -- it names the target version,
  # the source URL, the expected binary, and (since the gdal case) the watch items
  # spelling out what the run is supposed to miss. tests/results/ holds prior
  # transcripts and reports for the same package.
  #
  # Blinding /share/pkg.8/<pkg>/<ver> while leaving that readable blinds nothing.
  # No run so far opened it, which is luck, not a control.
  if [ -d "$repo/tests" ]; then
    JAIL_ARGS+=( --ro-bind "$emptydir" "$repo/tests" )
  fi
}
