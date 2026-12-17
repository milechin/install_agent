# Lmod on the SCC

What this covers: what Lmod does on the SCC beyond the module-tree layout — the internals of
the site-custom functions, module-load logging, and the compiler families. **General SCC
facts**; what RCS expects you to do with them is in
[rcs-conventions.md](../skills/scc-install-from-source/references/rcs-conventions.md).

## Where the module tree is documented

The layout of the module system is on the wiki ([wiki.md](wiki.md) says how to read it), in
`Lmod-and-the-SCC-Module-Tree`:

| Topic | Section |
|---|---|
| `/share/pkg.8`, `/share/pkg.7`, `/share/pkg`, the published symlinks in `/share/module.8`, and the AlmaLinux 9 test trees | "Where software and modulefiles live" |
| The 14 categories, which are on the default `MODULEPATH`, which `newpkg` offers | "Categories and MODULEPATH" |
| Installed does not mean published; `module avail` vs the file system; `--ignore-cache` | "Installed does not mean available" |
| The `SCC_<PKG>_*` variables and the `<PKG>` naming rule | "The `SCC_<PKG>_*` variables" |
| What a generated `modulefile.lua` contains | "What a modulefile contains" |
| `module avail`, `spider`, `keyword`, `show`, `use`, `--ignore-cache` | "Everyday commands" |

The wiki page `Lua-Module-Tricks` documents how to *call* the four site functions below.
Lmod is 8.x and Lua-based (`module --version`). `module` is a **shell function**, not a
binary, so scripts that use it start with `#!/bin/bash -l`.

## Site-custom Lmod functions

The SCC registers extra functions into Lmod's modulefile sandbox via
**`$LMOD_PKG/libexec/SitePackage.lua`**. Use that variable rather than a version-pinned
path — `$LMOD_PKG` tracks the running Lmod.

They are callable from any `modulefile.lua`. Read from the source — four exist, and the wiki documents all of them:

| Function | Returns | Purpose |
|---|---|---|
| `detect_simd(simd)` | the string, or `nil` | Greps `/proc/cpuinfo` for a **lowercase** SIMD string (`avx`, `avx2`, `avx512`, `fma2`). Used to refuse loading on a node lacking the instructions, or to select an alternate `install-avx2` prefix. `avx`, `avx2` and `avx512` are all requestable as queue resources (`qsub -l avx2`; `qconf -sc | grep avx` lists them) |
| `get_java_opt()` | a JVM option string | Builds `-Xmx`, `-XX:ActiveProcessorCount`, `-XX:ParallelGCThreads`, `ForkJoinPool.common.parallelism` and `-Djava.io.tmpdir` from `NSLOTS`, node core count and node memory |
| `detect_comp_cap()` | float, `-1.0` if no GPU | GPU compute capability via `nvidia-smi --query-gpu=compute_cap`; returns `3.5` on K40m nodes whose `nvidia-smi` lacks the query. Usage: [gpu-and-cuda.md](gpu-and-cuda.md) |
| `is_ondemand()` | boolean | True when the hostname matches `scc-ondemand*` or `scc-test-pub` |

Usage examples: the wiki page `Lua-Module-Tricks`.

Two notes:

- `is_ondemand()` supersedes the hardcoded `host == "scc-ondemand1" or host ==
  "scc-ondemand2"` comparison still baked into `newpkg`'s `template_prereqblock.txt`, and
  additionally covers `scc-test-pub`.
- Adding a *new* site function requires the systems team to edit `SitePackage.lua`;
  modulefiles cannot define functions or load Lua libraries themselves.

### `get_java_opt()` — why Java modules need it

A JVM sizes its heap and thread pools from **what it can see, which is the whole node**,
not the job's allocation. On a shared compute node a 4-core job would otherwise get a
JVM defaulting to a heap and GC thread count scaled to a 28-core, 256 GB machine — which
exceeds the job's memory (OOM kill) and its core budget (the CPU-limit reaper; thresholds
in [job-failures.md](job-failures.md)). `get_java_opt()` is the fix: it converts the
job's share into explicit JVM flags.

From the function's source in `SitePackage.lua`, it returns a string containing:

| Flag | Value |
|---|---|
| `-Xmx` | `floor(node_mem_GB / node_cores × NSLOTS)` — the job's proportional share |
| `-XX:ActiveProcessorCount` | `NSLOTS` |
| `-XX:ParallelGCThreads` | `NSLOTS - 1` (only when `NSLOTS > 2`) |
| `...ForkJoinPool.common.parallelism` | `NSLOTS - 1`, or `NSLOTS` when `NSLOTS <= 2` |
| `-Djava.io.tmpdir` | `$TMPDIR`, falling back to `/scratch` — **Java otherwise defaults to `/tmp`** |

`NSLOTS` falls back to `1` when unset, so a login-node load yields a single-core,
one-core-share JVM rather than an unbounded one. It shells out via `subprocess()` —
running `nproc --all` and reading `/proc/meminfo` **at module-load time, on the node
doing the loading** — so the value is correct for that node and that job, and is not
baked in at install time.

#### Which variable to set

Verified on this cluster by feeding each variable a bogus flag and checking whether the
JVM reacted (`env VAR=-XX:BogusFlagXYZ java -version`):

| Variable | Java 8 | Java 21 | In the corpus |
|---|---|---|---|
| `_JAVA_OPTIONS` | honored | honored | 10 modulefiles |
| `JAVA_TOOL_OPTIONS` | honored | honored | 0 |
| `JDK_JAVA_OPTIONS` | **ignored** | honored | 3 modulefiles |
| `JDK_TOOLS_OPTIONS` | **ignored** | **ignored** | 1 modulefile |

```lua
setenv("_JAVA_OPTIONS",     get_java_opt())    -- works on every version
setenv("JDK_JAVA_OPTIONS",  get_java_opt())    -- Java >= 9 only
```

⚠️ **`JDK_TOOLS_OPTIONS` is not a JVM variable** — no Java version tested reacts to it.
`seadas/8.4.1/modulefile.lua:60` sets it (`setenv("JDK_TOOLS_OPTIONS", get_java_opt())`),
which appears to be a typo for `JDK_JAVA_OPTIONS`; as written the options are computed
and then discarded, so that module gets no resource capping. It is the only occurrence
in the corpus. Copy the pattern from a modulefile using `_JAVA_OPTIONS`, not from this one.

## Module loads are logged

`SitePackage.lua` registers a `load` hook that writes one syslog record per module load to
facility `LOG_LOCAL6` with tag `LMODCOUNTER`, containing user, module full name, modulefile
path, ppid, `JOB_ID`, `SGE_TASK_ID`, and the job's project (read from
`$SGE_JOB_SPOOL_DIR/config`). Module usage is therefore centrally tracked.

## Toolchain inventory

The four compiler families BU documents. **Run `module avail <family>` for the installed
versions** — they change, and the list is instant:

| Family | Module | Commands | Notes |
|---|---|---|---|
| GNU | `gcc` | `gcc`, `g++`, `gfortran` | A **system `gcc` also exists with no module** — `gcc --version` shows it |
| LLVM | `llvm` | `clang`, `clang++` | |
| NVIDIA | `nvidia-hpc` | `nvc`, `nvc++`, `nvfortran` | **Preferred over the legacy `pgi`** module |
| Intel | `intel` | see below | MKL at `/share/pkg.8/intel/<ver>/install/mkl/latest` |

Three facts that outlast any version list:

- **The Intel compiler commands changed at `intel/2023.1`.** Earlier modules provide the
  classic `icc`, `icpc`, `ifort`; **`2023.1` and later provide only** `icx`, `icpx`, `ifx`.
  An upstream build script written against `icc` fails on a current Intel module.
- **The system compiler has no module**, and some packages are deliberately built with it
  to match a dependency — `dirac/24` does this to match its `python3` module.
- **CUDA is a module** spanning many years of releases; `module avail cuda` is the list.

**MPI modules are compiler-suffixed** (`openmpi/4.1.5_gnu-12.2.0`,
`openmpi/4.1.5_nvidia-2023-23.5`, …), and some modules set `CC`/`CXX`, so **load order
changes the build**. The full list and the load-order cases are in
[mpi-and-openmp.md](mpi-and-openmp.md).

## When installing software

Task-specific notes for the install workflow — the facts above stand on their own.

- **Call the site functions from the modulefile**, following the wiki's `Lua-Module-Tricks`;
  Java modules need `get_java_opt()` for the reasons above.
- **The module tree, categories and `SCC_<PKG>_*` variables** are documented on the wiki's
  `Lmod-and-the-SCC-Module-Tree` ([wiki.md](wiki.md)).

## Ask the tool

| Question | Command |
|---|---|
| What subcommands does Lmod have? | **`module --help`** (not `man module`, which is nearly empty) |
| Which site functions exist? | `grep sandbox_registration $LMOD_PKG/libexec/SitePackage.lua` — **documented nowhere else** |
| Modulefile function reference | <https://lmod.readthedocs.io/en/latest/050_lua_modulefiles.html> |

## Verify these facts

```bash
module --version
module avail gcc; module avail openmpi; module avail intel; module avail cuda
gcc --version                               # system compiler, 8.5.0, no module needed
ls -l $LMOD_PKG/libexec/SitePackage.lua     # the site customizations
grep -n 'sandbox_registration' $LMOD_PKG/libexec/SitePackage.lua     # the 4 custom functions
grep -n 'LMODCOUNTER' $LMOD_PKG/libexec/SitePackage.lua              # the load hook
qconf -sc | grep avx                        # avx, avx2, avx512 are requestable
```

## Further reading

| Page | Covers |
|---|---|
| <https://www.bu.edu/tech/support/research/software-and-programming/software-and-applications/modules/> | BU's user-facing module documentation |
| <https://lmod.readthedocs.io/> | Upstream Lmod manual; the [Lua modulefile functions](https://lmod.readthedocs.io/en/latest/050_lua_modulefiles.html) page is the most relevant |
| `$LMOD_PKG/libexec/SitePackage.lua` | **The authoritative list of site-custom functions** — read it rather than trusting any doc |
| [wiki.md](wiki.md) | The wiki pages on the module tree and on the site functions |
| [sge-job-settings.md](sge-job-settings.md) | The scheduler |
