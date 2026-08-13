# Job failures — killed, never started, or out of resources

What this covers: why a **job** died, and how to prove it rather than guess — the
enforcement daemons, exit codes, memory accounting, and the job states that never run.
**General SCC facts**, applicable to any job, not just an install.

Read this when something was killed, never started, or failed for a reason its own log
doesn't explain.

**This file is about the scheduler and the node, not about your code.** A compile that
fails to find a header, a link that cannot resolve a symbol, or a binary that loads the
wrong `.so` is a *build* failure — see
[build-failures.md](build-failures.md). Renamed from `troubleshooting.md`
in 2026-08: the old name promised both and delivered only this half.

## Enforcement: the process reapers

BU runs four reaper daemons. They are the mechanism behind several rules that would
otherwise look like style preferences:

| Reaper | Where | Threshold | Consequence |
|---|---|---|---|
| Login node | Login nodes | Total CPU time **> 15 minutes AND > 25% of the process's lifetime** | Process killed; email from `root@scc.bu.edu` |
| CPU limit | Compute nodes | Job's `Rate (%)` exceeds **(requested cores + 1) × 100%**, and only after the job has run **≥ 5 minutes** | **The job is terminated** |
| Idle GPU | Shared queues, `ece`/`ece-long`/`ece-pub`, `cds-gpu`, `academic-gpu` | GPU utilization 0% sampled every 5 min for **24 consecutive samples (2 hours)** | Job terminated |
| Unassigned GPU | Compute nodes | Touching a GPU not in `$CUDA_VISIBLE_DEVICES`, or any non-batch GPU use | Process killed |

### How the CPU-limit reaper actually measures

It watches one field, `Rate (%)` — the **integral of CPU consumed over the job's lifetime**,
for the job as a whole, not per process. How many processes or threads the job spawns is
irrelevant; only the total matters. For a 1-core job a sustained rate of 180% survives and
201% is killed, because the ceiling is cores + 1.

Live view:

```bash
/usr/local/etc/pr1.x -b     # batch jobs only; find yours by job ID or owner
/usr/local/etc/pr1.x -a     # all processes
```

The current idle-GPU queue list lives in `/usr/local/etc/low_gpu_util_reaper.pl`. Reaper
emails are archived under `/usr1/scv/reaper/archive`.

### Two consequences for installs

- **`make -j$NSLOTS` is not a courtesy — but it has one core of headroom.** The ceiling is
  `NSLOTS + 1`, so `-j$NSLOTS` is safe while a hardcoded larger `-j` risks losing the whole
  build. This applies to every parallelism setting: `-j`, `OMP_NUM_THREADS`, `ctest -j`,
  `./b2 -j`. RCS's wiki identifies the recurring cause as software that detects the machine's
  core count instead of reading `$NSLOTS`.
- **A build on a login node dies** once it exceeds 15 minutes of CPU time *and* 25% of its
  lifetime. BU's
  [best practices](https://www.bu.edu/tech/support/research/system-usage/running-jobs/best-practices/)
  page lists login nodes as intended for "file editing, file transfer, compilation and light
  debugging" — so a trivial compile there is sanctioned. A real package build is a "long
  process" and will be reaped. `SKILL.md` is deliberately stricter and requires every build
  to run inside a job.

## Exit status 137 — something killed the job

**137 = 128 + 9**, i.e. `SIGKILL` delivered from outside the program. Three common causes:

| Cause | How to confirm |
|---|---|
| Hit the wall-clock limit | `qacct -j <id>`: runtime ≈ the requested `h_rt`. A job length of exactly 12:00:00 or 24:00:00 is the giveaway |
| Out-of-memory killer | On the node the job ran on, `less /var/log/messages` (staff only) or `dmesg -T` (any user, last 24h). Search `Out of memory` / `Kill`. OOM prints many lines as the kernel hunts for a victim |
| Process reaper (too many cores) | The user gets an email; killed PIDs appear in `messages` with **no explanation** — that absence is what distinguishes it from OOM |

To confirm an OOM kill:

```bash
qacct -j <jobID>            # find which node it ran on
ssh scc-***
less /var/log/messages      # staff only; search "Out of memory" or "Kill"
dmesg -T                    # any user, last 24h only
```

An OOM entry looks like:

```
kernel: Out of memory: Kill process 30671 (R) score 112 or sacrifice child
kernel: Killed process 30671 (R), UID 260888, total-vm:31056936kB, anon-rss:30413688kB, ...
```

Per RCS's wiki, the OOM killer typically kills a **single process** rather than the whole
job, which may keep running for a while afterwards — so the visible failure can surface far
from the real cause.

## Reading memory usage from qacct

⚠️ **`maxvmem` is not a reliable measure of memory used.** RCS states this directly: virtual
memory is a hint about what a program *might* use, not what it did. Three fields, none
individually sufficient:

`qacct` reads the accounting file, which is only written when a job **finishes** — asking
about a running job returns `error: job id ... not found`. Use `qstat -j <id>` for a live
job (its `usage` line carries the current `maxvmem`).

| Field | What it is | Caveat |
|---|---|---|
| `maxvmem` | Peak **virtual** memory | Can wildly overstate real usage |
| `ru_maxrss` | Peak RSS in **kilobytes**, from the kernel | Tracks the parent (and maybe its threads) only — undercounts when the work happens in child/grandchild processes |
| `mem` | Integral of memory use, in **GB·cpu·seconds**, from SGE | Covers all parent and child processes, but is an average over time, so a short spike is invisible. `mem / cpu` ≈ average GB |

A sanity check on `ru_maxrss`: add `ru_utime` + `ru_stime` and compare to `cpu`. If they're
close, the accounting captured the whole process tree and `ru_maxrss` can be trusted; if
not, fall back to `mem`.

All of these are sampled while the job runs, so a job that used 1 GB and then requested an
impossible amount may be recorded as having successfully used 1 GB. Values may also be
inaccurate for **interactive** jobs — which includes any build run under `qrsh`.

**The field definitions are in `man accounting`, not `man qacct`** — the latter documents the
command's flags and says nothing about `maxvmem` or `ru_maxrss`. `man getrusage` explains
what the kernel-side `ru_*` values actually measure.

## A job that never runs — Eqw

A job in state **`Eqw`** will never start and must be deleted and resubmitted once the cause
is fixed:

```bash
qstat -j <jobID> | grep error
```

Common causes for a hand-written `test.qsub`:

| Cause | Check |
|---|---|
| **Windows CRLF line endings** | `file test.qsub` reports "with CRLF line terminators" |
| `cd`/`chdir` into a path that doesn't exist | the error text from `qstat -j` |
| Wrong directory permissions | clearable in place with `qmod -cj <jobID>` |

## A job that never starts — no matching queue

**"Unable to run job: error: no suitable queues"** means no queue satisfies the requested
combination. RCS's troubleshooting wiki names the most frequent trigger as asking for more
than 12 hours with a resource mix only buy-in `-pub` queues could satisfy — and **98 of the
100 `-pub` queues do cap at exactly 12:00:00**.

Find what *would* satisfy a request, without submitting:

```bash
qselect -l h_rt=48:00:00 -l mem_per_core=16G -pe omp8 -U $USER
qselect -l gpu_type=A100 | wc -l          # how many nodes match
qconf -srqs                               # resource quota sets, incl. queue policies
```

A request that is merely *unlikely* rather than impossible produces no error and simply
waits — wait time is roughly inverse to the number of nodes that match. Some impossible
requests also fail to trigger the error message and wait forever.

## Quota failures

Jobs fail with assorted confusing errors when a quota is exhausted. Check both:

```bash
quota -s                 # home directory usage vs quota
pquota -u                # project space, by user
```

The home quota also has a **file count** limit. To find which directory holds the files:

```bash
du -a | sed '/.*\.\/.*\/.*/!d' | cut -d/ -f2 | sort | uniq -c
```

Quota figures and the `.cache`/`.local` problem: [scc-environment.md](scc-environment.md).

## Node and job logs

| Path | Contents |
|---|---|
| `/var/log/messages` | Kernel messages on a node, incl. OOM kills and ECC errors (staff only) |
| `/var/spool/sge/$HOSTNAME` | Node-specific SGE logs, including its own `messages` |
| `/usr/local/sge/qmaster/job_scripts/<JOBID>` | The submitted script, for a running job |
| `/usr1/scv/reaper/archive` | Archived reaper emails |

Jobs launched with `qrsh` or `qsub -b y` have no script in `job_scripts`, since there is no
script file to spool.

## When installing software

Task-specific notes for the install workflow — the facts above stand on their own.

- **A build killed at exactly 12:00:00** almost certainly hit the submission default, not a
  bug in the build.
- **`make -j` above `$NSLOTS`** trips the CPU-limit reaper and loses the whole build; the
  usual source is a build system that reads the machine's core count.
- **`Eqw` on a `test.qsub`** is most often a script-level problem (CRLF endings, a bad `cd`),
  not a module problem — see [testing-and-promotion.md](../skills/scc-install-from-source/references/testing-and-promotion.md).
- **Record accepted failures in `notes.txt`** with the reasoning, rather than silently
  dropping them. See [rcs-conventions.md](../skills/scc-install-from-source/references/rcs-conventions.md).

## Ask the tool

| Question | Command |
|---|---|
| What did a finished job use? | `qacct -j <id>` — **field meanings in `man accounting`**, not `man qacct` |
| What is a running job doing? | `qstat -j <id>` (its `usage` line carries the live `maxvmem`) |
| Why is this job in `Eqw`? | `qstat -j <id> \| grep error` |
| Is a job over its CPU allocation right now? | `/usr/local/etc/pr1.x -b` |
| Which queues would satisfy this request? | `qselect -l ... -U $USER` |
| Was a process OOM-killed on this node? | `dmesg -T` (any user, 24h) or `/var/log/messages` (staff) |
| Am I over quota? | `quota -s`, `pquota -u` |
| What do the `ru_*` fields measure? | `man getrusage` |

This file documents what those don't say: the reaper thresholds, which memory fields to
trust and why, how to tell an OOM kill from a reaper kill, and that `qacct` has no record of
a running job.

## Verify these facts

```bash
ls -l /usr/local/etc/pr1.x /usr/local/etc/low_gpu_util_reaper.pl
ls -d /usr1/scv/reaper/archive
command -v qselect qmod qacct qhost
# qacct only knows about FINISHED jobs — on a running job it says "job id ... not found".
# Use a completed job's ID here; for a running job use `qstat -j <id>` instead.
qacct -j <finished-jobID> | grep -E 'maxvmem|ru_maxrss|^mem|^cpu|ru_utime|ru_stime'
quota -s; pquota -u
dmesg -T | tail -5
```

## Further reading

| Page | Covers |
|---|---|
| <https://www.bu.edu/tech/support/research/system-usage/running-jobs/process-reaper/> | The four reapers and their thresholds |
| <https://www.bu.edu/tech/support/research/system-usage/running-jobs/best-practices/> | What login nodes may be used for |
| <https://www.bu.edu/tech/support/research/system-usage/running-jobs/tracking-jobs/> | `qstat`, `qdel`, `qacct` |
| <https://www.bu.edu/tech/support/research/system-usage/using-file-system/storage-quotas/> | Quota figures and over-quota behaviour |
| `bu-rcs/SCC-Job-Troubleshooting` wiki | **The authoritative source for this whole file** — see `Process-Reaper`, `Out-of-Memory`, `Common-Job-Errors`, `Queues-and-Nodes`, `GPU-Issues`, `Module-Issues`. ⚠️ private — read it with the `gh` recipe in [finding-prior-installs.md](../skills/scc-install-from-source/references/finding-prior-installs.md) |
