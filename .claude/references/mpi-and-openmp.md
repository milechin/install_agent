# MPI and OpenMP

What this covers: how parallel work is expressed on the SCC — the compiler/MPI module
pairing, the parallel environments, process and thread placement on dual-socket nodes, and
how to check that ranks are launched through the batch system. **General SCC facts**; the
compiler-matching practice is flagged as convention.

Read this whenever MPI or OpenMP is involved.

## Compiler and MPI must match

OpenMPI modules are **compiler-suffixed**, and the suffix names the compiler the MPI was
built with. The naming scheme, which is the durable part:

```
openmpi/<mpi-version>                      # built with the system compiler
openmpi/<mpi-version>_gnu-<gcc-version>
openmpi/<mpi-version>_intel-<year>
openmpi/<mpi-version>_nvidia-<release>
openmpi/<mpi-version>_pgi-<version>        # legacy
```

Run `module avail openmpi` for what is actually installed. Pairing a mismatched compiler and
MPI is a link-time or run-time failure, not a warning.
BU's guidance is to load the compiler first and then the matching OpenMPI module. Full
toolchain inventory: [lmod.md](lmod.md).

**Module load order changes the build.** The OpenMPI module sets `CC` and `CXX` to the MPI
wrappers. Two documented consequences from the corpus:

- `root/6.32.06` loads `llvm` before `gcc` and `openmpi` — *"Load in this order so that CC,
  CXX vars are set right."*
- `boost/1.83.0` explicitly `unset`s `CC` and `CXX` after loading OpenMPI, so the wrappers
  aren't used for everything.

Wrapper commands are `mpicc`, `mpic++`/`mpicxx`, `mpif90`. A substantial minority of builds
(14 of the 37 that load an `openmpi` module) reference them by absolute path through the
module's own variables. In every one of those cases the path is being passed as the *value
of a build-system configuration option* that expects a path rather than a command name:

```bash
-DMPI_C_COMPILER=$SCC_OPENMPI_DIR/bin/mpicc        # cmake (berkeleygw)
echo "using mpi : $SCC_OPENMPI_BIN/mpic++ ;"       # boost user-config.jam
--with-mpi-dir=$SCC_OPENMPI_DIR                    # petsc-style configure (fenicsx)
```

So the pattern to recognize is the option, not the compiler: when a build system asks *where*
MPI is rather than *what* to run, `$SCC_OPENMPI_DIR`/`_BIN`/`_INCLUDE` is the answer. See the
`SCC_<PKG>_*` convention on the wiki's `Lmod-and-the-SCC-Module-Tree` ([wiki.md](wiki.md)).

Find the packages that load an `openmpi` module with the dependency recipes in [finding-prior-installs.md](../skills/scc-install-from-source/references/finding-prior-installs.md).

## Parallel environments

`qconf -spl` lists all configured PEs. Two families matter:

- **`omp`** — shared memory, all slots on **one** host:
  `omp`, `omp8`, `omp12`, `omp16`, `omp20`, `omp28`, `omp32`, `omp36`, `omp64`, `omp68`
- **`mpi`** — may span hosts: `mpi`, `mpi4`, `mpi8`, `mpi12`, `mpi16`, `mpi20`, `mpi28`,
  `mpi32`, `mpi36`, `mpi64`, `mpi68`, plus many `mpi_<n>_tasks_per_node*` variants

`-pe mpi_<n>_tasks_per_node <N>` requests `N` total slots laid out `n` per node — so
`-pe mpi_28_tasks_per_node 112` is four 28-core nodes. `$PE` reports what was actually
granted, `$NHOSTS` how many hosts, and `$PE_HOSTFILE` the per-host slot breakdown. See
[sge-job-settings.md](sge-job-settings.md).

With `NHOSTS=1`, `$NSLOTS` is directly usable as a thread or process count. With
`NHOSTS > 1` the per-host split has to be read from `$PE_HOSTFILE`.

BU documents the recommended `-pe omp` core counts as **1–4, 8, 16, 28, or 36** on shared
nodes.

## Launching ranks through the batch system

RCS's troubleshooting wiki records that **some MPI software starts its remote ranks by
`ssh`-ing to the secondary nodes instead of going through the batch system**, and that
*"users jobs will not run correctly (they do not have privileges to `ssh` in this way)"*.

That is the extent of what the source states. It does not quantify how often this happens,
and it makes no claim about whether a staff-run build would behave differently — so check
rather than assume either way.

Check it while a test job runs — the MPI processes must appear in the **batch** listing:

```bash
/usr/local/etc/pr1.x -b     # batch jobs; MPI ranks should be here
/usr/local/etc/pr1.x -a     # all processes
```

If the ranks show up only under `-a`, the launch mechanism is wrong and the package needs
reconfiguring to use the batch system.

## Validating placement with xthi

`xthi/1.0` is an SCC module built for exactly this: a hybrid MPI + OpenMP probe that reports
which node, rank and thread each process is, and which cores it is allowed to run on. Its
`module help` carries worked examples.

```bash
module load openmpi/<ver>        # xthi declares openmpi as a prereq
module load xthi/1.0
export OMP_NUM_THREADS=2
mpirun -np 6 --map-by node --rank-by core xthi | sort
```

```
Rank 0, thread 0, on scc-ja1. core = 0,2,4,6,8,10,
Rank 0, thread 1, on scc-ja1. core = 0,2,4,6,8,10,
Rank 1, thread 0, on scc-ja1. core = 1,3,5,7,9,11,
Rank 2, thread 0, on scc-jb2. core = 0,2,4,6,8,10,
...
```

Threads are bound to the socket where they were spawned by default.

## Hybrid MPI + OpenMP placement

The 16- and 28-core nodes are **dual socket** — a pair of 8- or 14-core CPUs — so placement
flags matter. To run one MPI process per socket with 14 threads each across four 28-core
nodes:

```bash
#$ -pe mpi_28_tasks_per_node 112

module load gcc/9.3.0
module load openmpi/3.1.4_gnu-9.3.0

export OMP_NUM_THREADS=14

mpirun -np 8 --map-by numa:span --bind-to socket \
       --rank-by core prog_name ...args...
```

`man mpirun` documents these flags in full (`mpirun --help placement` is a shorter summary).
What it can't tell you is the SCC-specific reason to use them: **the 16- and 28-core nodes
are dual-socket**, so a process left unbound can be migrated across sockets and lose its
memory locality. `--map-by numa:span` puts one process per memory controller,
`--bind-to socket` pins it there, and `--rank-by core` numbers ranks node by node.

## OpenMP thread count

Set `OMP_NUM_THREADS` from `$NSLOTS`, never from the machine's core count — exceeding the
slot budget gets the job killed ([job-failures.md](job-failures.md)):

```bash
export OMP_NUM_THREADS=$NSLOTS
```

A modulefile can do this for the user, defaulting to `"1"` when `NSLOTS` is unset. **Do not
default to 0 or an empty string** — to OpenMP those mean "all cores":

```lua
local nslots = os.getenv("NSLOTS") or "1"
setenv("OMP_NUM_THREADS", nslots)
```

For Java software, the site function `get_java_opt()` derives thread and heap limits from
`NSLOTS` and node memory. Both are documented in [lmod.md](lmod.md).

## When installing software

Task-specific notes for the install workflow — the facts above stand on their own.

- **Record the exact `module load` lines** in `notes.txt`, in the order that worked — load
  order changes the build.
- **Check the launch mechanism** with `pr1.x -b` before promoting, since a package that
  `ssh`es to other nodes will fail for users.
- **Validate placement with `xthi`** after building, rather than assuming the flags took.
- **Keep every parallelism knob inside `$NSLOTS`** — see
  [job-failures.md](job-failures.md).
- Find precedents with the dependency recipes in
  [finding-prior-installs.md](../skills/scc-install-from-source/references/finding-prior-installs.md).

## Ask the tool

> ⚠️ **Man pages and `--help` for module-provided software only exist once the module is
> loaded.** Module-supplied man pages live under the package's own tree and reach `MANPATH`
> only via the modulefile, so `man mpirun` on a bare shell returns *"No manual entry"* while
> after `module load openmpi` it resolves to `$SCC_OPENMPI_DIR/share/man/man1/mpirun.1`
> (verified). The same mechanism applies to `conda`, `ccmake` and anything else a module
> provides — so check whether the module is loaded before concluding a tool is undocumented.

| Question | Command |
|---|---|
| What do the placement flags do? | **`man mpirun`** (`mpirun --help placement` for a summary) |
| Which MPI builds are installed? | `module avail openmpi` |
| What parallel environments exist? | `qconf -spl`, `qconf -sp <pe>` |
| Where did my ranks and threads actually land? | **`xthi`** — load an `openmpi` module first, it is a declared prereq; then `module help xthi/1.0` for examples |
| Is this job launching through the batch system? | `/usr/local/etc/pr1.x -b` vs `-a` |

This file documents what those don't say: the compiler-suffix naming scheme, the load-order
trap where an MPI module overwrites `CC`/`CXX`, the dual-socket node layout, and the
`ssh`-instead-of-batch failure mode.

## Verify these facts

```bash
module avail openmpi                       # the compiler-suffixed builds
module avail xthi
qconf -spl | grep -E '^(omp|mpi)'
echo "PE=$PE NHOSTS=$NHOSTS NSLOTS=$NSLOTS"; cat $PE_HOSTFILE
ls -l /usr/local/etc/pr1.x
grep -lI 'module load openmpi' /share/pkg.8/*/*/notes.txt | wc -l
grep -n 'CC, CXX' /share/pkg.8/root/6.32.06/notes.txt
grep -n 'unset CC' /share/pkg.8/boost/1.83.0/notes.txt
```

## Further reading

| Page | Covers |
|---|---|
| <https://www.bu.edu/tech/support/research/software-and-programming/programming/multiprocessor/> | BU's OpenMP and MPI documentation |
| <https://www.bu.edu/tech/support/research/system-usage/running-jobs/parallel-batch/> | Requesting parallel resources |
| <https://www.bu.edu/tech/support/research/system-usage/running-jobs/interactive-mpi/> | Interactive MPI sessions |
| <https://www.bu.edu/tech/support/research/software-and-programming/programming/compilers/> | Compiler families and matching MPI |
| `bu-rcs/SCC-Job-Troubleshooting` wiki → `MPI-Issues` | Batch-system launching, `xthi` examples, hybrid placement. ⚠️ private — see the `gh` recipe in [finding-prior-installs.md](../skills/scc-install-from-source/references/finding-prior-installs.md) |
