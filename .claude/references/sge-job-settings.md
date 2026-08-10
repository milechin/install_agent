# Reading SGE job settings

What this covers: the batch system as configured here — how to read a job's settings and
how to request resources. **General SCC facts**, applicable to any job.

Related: GPU specifics in [gpu-and-cuda.md](gpu-and-cuda.md); parallel environments and
process placement in [mpi-and-openmp.md](mpi-and-openmp.md); why a job was killed or never
ran in [troubleshooting.md](troubleshooting.md).

## The scheduler

Grid Engine (SGE lineage — `Univa`/`OGS` era paths are visible in the environment).

| | |
|---|---|
| `SGE_ROOT` | `/usr/local/sge/sge_root` |
| Binaries | `/usr/local/bin/{qsub,qrsh,qstat,qconf,qdel,qacct,qhost,qselect,qmod,...}` |
| `SGE_BINARY_PATH` | e.g. `/usr/local/ogs-ge2011.11.p1/sge_root/bin/linux-x64` |
| `SGE_CELL` | `default` |

## Am I inside a job?

The job variables exist only inside a job:

```bash
echo "host=$(hostname)  NSLOTS=${NSLOTS:-UNSET}  JOB_ID=${JOB_ID:-UNSET}"
```

`UNSET` means this shell is not in a job (a login node, or a plain `ssh`). This is the
mechanical test; whether a build is *allowed* outside a job is a rule and lives in
`SKILL.md`.

## Job environment variables

Values below are from a live `qrsh` session, as examples of shape:

| Variable | Example | Meaning |
|---|---|---|
| `JOB_ID` | `7118577` | Numeric job ID |
| `JOB_NAME` | `vscode-remote-….milechin-52164` | Job name |
| `NSLOTS` | `16` | **Slots (cores) granted — the parallelism budget** |
| `PE` | `omp16` | Parallel environment actually assigned |
| `QUEUE` | `p16` | Queue instance the job landed in |
| `NHOSTS` | `1` | Number of hosts in the allocation |
| `PE_HOSTFILE` | `/var/spool/sge/scc-ph5/active_jobs/7118577.1/pe_hostfile` | Per-host slot breakdown |
| `TMPDIR` | `/scratch/7118577.1.p16` | Per-job scratch, removed at job end |
| `RESTARTED` | `0` | `1` if the job was restarted |
| `SGE_TASK_ID` | `undefined` | `undefined` ⇒ **not** an array task |
| `SGE_TASK_FIRST` / `_LAST` / `_STEPSIZE` | `undefined` | Array bounds, when it is an array job |
| `SGE_O_HOST` | `geo` | Host the job was **submitted from** |
| `SGE_O_WORKDIR`, `SGE_O_HOME`, `SGE_O_PATH`, `SGE_O_SHELL` | — | Submission-side context, *not* the job's own |
| `ARC` | `linux-x64` | Architecture tag |

`SGE_O_*` describes where the job came from, not where it is running — `SGE_O_HOST=geo`
while `hostname` is `scc-ph5`. Don't read `SGE_O_PATH` as the current `PATH`.

`$PE_HOSTFILE` holds one line per host: `<host> <slots> <queue> <UNDEFINED|affinity>`

```
scc-ph5.scc.bu.edu 16 p16@scc-ph5.scc.bu.edu UNDEFINED
```

With `NHOSTS=1` all slots are on one machine, so `$NSLOTS` is usable directly as a
thread/process count. With `NHOSTS>1` the per-host split has to come from this file.

## Which parallel environment did I get?

`$PE` reports the environment actually granted — `omp16` above, from a request of `omp`.
`qconf -spl` lists all configured PEs. The two families (`omp`, single host; `mpi`, may span
hosts) are enumerated with the placement flags in
[mpi-and-openmp.md](mpi-and-openmp.md).

## Starting an interactive job

```bash
qrsh -P <project> -pe omp <cores>
qrsh -P <project> -pe omp 4 -l h_rt=24:00:00        # override the 12h default
qrsh -P <project> -l gpus=1 -l gpu_c=6.0 -pe omp 4  # with a GPU
```

This is run from a login node; the resulting shell has all the variables above set. The
project (`-P`) is the accounting group the time is charged to.

`$NSLOTS` is what parallel builds and test runs read from:

```bash
make -j$NSLOTS
export OMP_NUM_THREADS=$NSLOTS
```

## Resource request options

Same directives for `qrsh` and `qsub` (as `#$ -option value` in a script). `man qsub`
documents every flag; **`qconf -sc` lists every `-l` resource this cluster defines**, with its
type and shortcut. Below are only the ones that matter for an install, plus the SCC-specific
behaviour a man page won't tell you:

| Directive | Why it matters here |
|---|---|
| `-P <project>` | Project charged. Mandatory for Medical Campus users |
| `-l h_rt=hh:mm:ss` | **Submission default is 12 hours**; several corpus builds run longer than that. Distinct from the per-queue cap, below |
| `-pe omp <N>` | N cores on one node. BU recommends **1–4, 8, 16, 28 or 36** on shared nodes |
| `-pe mpi_<n>_tasks_per_node <N>` | N slots total, `n` per node — see [mpi-and-openmp.md](mpi-and-openmp.md) |
| `-l mem_per_core=<size>` | e.g. `8G`; total = cores × this. Size it from evidence, not guesswork ([troubleshooting.md](troubleshooting.md)) |
| `-l gpus=`, `-l gpu_c=`, `-l gpu_type=`, `-l gpu_memory=` | GPU selection — see [gpu-and-cuda.md](gpu-and-cuda.md). Note the complex is really named `gpu_compute_capability`; `gpu_c` is its shortcut |
| `-l avx` | Only nodes with AVX — the flag that pairs with `detect_simd()` in a modulefile ([lmod.md](lmod.md)) |
| `-l cpu_arch=<arch>` | Negate with `-l cpu_arch=\!skylake` |
| `-l buyin=false` | Exclude buy-in resources |
| `-v VAR=value` | **`qrsh` does not accept `-v`** — relevant to GPU compute mode |
| `-t <N>` | Array job, up to 75,000 tasks |

Values accept patterns, not just literals (`-l gpu_type="A100\|A40"`); `man sge_types`
documents the syntax. Escape `!` and `|` at the command line, but not inside a batch script.

BU documents the recommended `-pe omp` core counts as **1–4, 8, 16, 28, or 36** on shared
nodes. Memory per node across the cluster: 64, 128, 192, 256, 512 and 1024 GB configurations.

**Two different 12-hour numbers — don't conflate them:**

- The **submission default**: omit `-l h_rt` and you get 12 hours, whatever queue you land in.
- The **per-queue cap**: the maximum a queue will accept. `qconf -sq <queue>` shows it.
  Measured across the cluster: shared queues run to `120:00:00`, `academic` queues to
  `48:00:00`, and **98 of the 100 buy-in `-pub` queues cap at exactly `12:00:00`** (the two
  exceptions sit at `00:01:00`, effectively closed). That `-pub` cap is why a request for more
  than 12 hours can produce *"no suitable queues"*
  ([troubleshooting.md](troubleshooting.md)).

So asking for `-l h_rt=48:00:00` is not automatically safe: it must be under the cap of a
queue you can actually reach. `qconf -sq <queue>` and `qselect` answer that.

**The default matters for builds.** Several installs in the corpus document multi-hour builds
(`root/6.32.06`: "multiple hours"; `openfoam/13`: "~1.25 hours"), so a long build in a
default-limit job can be killed mid-compile. Request `h_rt` deliberately.

If a request produces *"no suitable queues"* or simply waits forever, see
[troubleshooting.md](troubleshooting.md) for `qselect` and the queue-matching rules.

## GPUs

Request flags are in the table above. Hardware inventory, compute capabilities,
`$CUDA_VISIBLE_DEVICES`, exclusive-process mode and CUDA build requirements:
[gpu-and-cuda.md](gpu-and-cuda.md).

## Inspecting a job

```bash
qstat                       # your jobs
qstat -u <userID>           # by user
qstat -u '*' -q <queue>     # who else is in a queue
qstat -j $JOB_ID            # full detail: submission_time, owner, sge_o_*, resources
qdel <jobID>                # remove from the queue / kill
qhold <jobID>               # prevent from starting
qrls <jobID>                # release a hold
qacct -j <jobID>            # completed-job accounting
qacct -d 7 -o <userID> -j   # last 7 days for a user
qhost                       # node inventory
qhost -F                    # currently free resources per host
qgpus [-v]                  # GPU inventory
qselect -l <resource>=<v>   # which queues would satisfy a request
cat $PE_HOSTFILE            # host/slot layout
qconf -spl                  # configured parallel environments
qconf -sq <queue>           # a queue's configuration
qconf -se <host>            # a node's full definition
qconf -srqs                 # resource quota sets (per-user and queue limits)
```

All of the above are present in `/usr/local/bin`.

`qstat -j` reports `job_number`, `exec_file`, `submission_time`, `owner`, `uid`, `group` and
the `sge_o_*` submission context. For a **running** job the submitted script is spooled at
`/usr/local/sge/qmaster/job_scripts/<JOBID>` — though jobs launched with `qrsh` or
`qsub -b y` have no script there.

Interpreting `qacct`'s memory fields is genuinely subtle — see
[troubleshooting.md](troubleshooting.md) before trusting `maxvmem`.

## When installing software

Task-specific notes for the install workflow — the facts above stand on their own.

- **Builds run inside a job, never on a login node** — `SKILL.md` requires it, and
  [troubleshooting.md](troubleshooting.md) gives the enforcement threshold.
- **`$NSLOTS` is the parallelism budget** for `make -j`, `OMP_NUM_THREADS` and `ctest -j`.
  Exceeding it loses the build.
- **Request `-l h_rt` deliberately.** The 12-hour submission default has killed multi-hour
  builds in this corpus; check the target queue's cap too.
- **Size memory from a previous run** rather than requesting a large node speculatively — and
  read the right `qacct` field ([troubleshooting.md](troubleshooting.md)).

## Ask the tool

Prefer these over anything written here — they are authoritative and never go stale:

| Question | Command |
|---|---|
| What `-l` resources exist, and of what type? | **`qconf -sc`** |
| What does a `qsub`/`qrsh` flag do? | `man qsub`, `man qrsh` |
| How do I express a pattern in `-l`? | `man sge_types` |
| Which queues satisfy this resource combination? | `qselect -l ... -U $USER` (`man qselect`) |
| What parallel environments exist? | `qconf -spl`, then `qconf -sp <pe>` |
| How is this queue configured — including its `h_rt` **cap**? | `qconf -sq <queue>` |
| What are the per-user / queue limits? | `qconf -srqs` |
| What does this node actually have? | `qconf -se <host>`, `qhost -F` |
| What GPUs are free right now? | `qgpus`, `qgpus -v` |
| What did a finished job use? | `qacct -j <id>` — field meanings in **`man accounting`**, not `man qacct` |

This file documents what those commands *don't* say: which flags matter for an install, the
12-hour default's consequences, and the enforcement behaviour in
[troubleshooting.md](troubleshooting.md).

## Verify these facts

```bash
echo "$SGE_ROOT"; command -v qsub qrsh qstat qconf qacct qhost qgpus qdel qhold qrls qselect
qconf -sc | head -20                     # the authoritative -l resource list
env | grep -E '^(JOB_ID|JOB_NAME|NSLOTS|PE|QUEUE|NHOSTS|PE_HOSTFILE|TMPDIR|RESTARTED|SGE_)'
cat $PE_HOSTFILE
qconf -spl | grep -E '^(omp|mpi)'
qstat -j $JOB_ID | head
qgpus                              # live GPU types and availability
```

## Further reading

BU's public SCC documentation. Re-read these when a limit or flag here looks stale, or cite
one to the user when explaining a scheduler behavior:

| Page | Covers |
|---|---|
| <https://www.bu.edu/tech/support/research/system-usage/running-jobs/> | Hub for everything below |
| <https://www.bu.edu/tech/support/research/system-usage/running-jobs/submitting-jobs/> | `qsub` directives, `-pe omp` recommended core counts |
| <https://www.bu.edu/tech/support/research/system-usage/running-jobs/interactive-jobs/> | `qrsh`, the 12-hour default, GPU request examples |
| <https://www.bu.edu/tech/support/research/system-usage/running-jobs/resources-jobs/> | `h_rt`, `mem_per_core`, `qgpus`, node memory configurations, networks, `/scratch` retention |
| <https://www.bu.edu/tech/support/research/system-usage/running-jobs/allocating-memory-for-your-job/> | Memory model and `mem_per_core`. Note it points at `maxvmem`; RCS's own troubleshooting wiki says that field is unreliable — see [troubleshooting.md](troubleshooting.md) |
| <https://www.bu.edu/tech/support/research/system-usage/running-jobs/tracking-jobs/> | `qstat`, `qdel`, `qhold`, `qrls`, `qacct` |
| <https://www.bu.edu/tech/support/research/system-usage/running-jobs/batch-script-examples/> | Worked `qsub` scripts |
| `bu-rcs/SCC-Job-Troubleshooting` wiki → `Queues-and-Nodes`, `SGE-Related` | Queue matching, `qconf` recipes, `acctool`. ⚠️ private — see the `gh` recipe in [finding-prior-installs.md](../skills/scc-install-from-source/references/finding-prior-installs.md) |
