# Lmod on the SCC

What this covers: the module system as configured here — `MODULEPATH`, categories, the
`SCC_<PKG>_*` variables modulefiles export, modulefile structure, the site-custom Lmod
functions, and the available compiler families. **General SCC facts**; what RCS expects you
to do with them is in
[rcs-conventions.md](../skills/scc-install-from-source/references/rcs-conventions.md).

## Version and mechanism

Lmod 8.x, Lua-based — run `module --version` for the exact release. `module` is a **shell
function**, not a binary: `which module` finds nothing, and it cannot be invoked from a
non-shell context or a `Popen` without a login shell. This is why generated scripts start
with `#!/bin/bash -l`.

## MODULEPATH

The live default `MODULEPATH`, in order:

```
/share/module.9/rcstools
/share/module.8/bioinformatics
/share/module.8/chemistry
/share/module.8/gis
/share/module.8/imaging
/share/module.8/libraries
/share/module.8/machine-learning
/share/module.8/math-eng
/share/module.8/programming
/share/module.8/statistics
/share/module.8/utilities
/share/module.8/visualization
```

Two things that are easy to get wrong:

1. **`rcstools` resolves from `/share/module.9`**, not `module.8` — even though every
   other entry is `module.8`. (RCS staff tools such as `pkgautotest`, `projinfo`,
   `scc-info` live there.)
2. **`hadoop` and `test` exist under `/share/module.8` but are NOT on the default
   `MODULEPATH`.** A module in either is invisible until you `module use` its directory.
   This is the mechanism the staging tree relies on.

## Categories

`/share/module.8` contains 14 directories:

```
bioinformatics  chemistry  gis  hadoop  imaging  libraries  machine-learning
math-eng  programming  rcstools  statistics  test  utilities  visualization
```

`newpkg` accepts only **12** of these as a package category — it excludes `rcstools`
and `test` (see [newpkg.md](../skills/scc-install-from-source/references/newpkg.md)). The category determines which
`/share/module.8/<category>/` directory a package's modulefile symlink goes into.

## Installed is not the same as available

A directory under `/share/pkg.8` is **not** evidence that a module exists. What
publishes software to users is the modulefile symlink under `/share/module.8/<category>/`
reached via `MODULEPATH` — not the install tree.

**95 of 559** versioned `/share/pkg.8/<pkg>/<version>/` directories have no
corresponding published modulefile (measured 2026-08; ~18%). Real examples:
`r/4.5.2`, `freesurfer/7.3.2_CentOS-8`, `matlab/MSH_new`, `beast2/2.7.5`,
`libsbml/5.19.17_gcc-12.2.0`.

An install tree can be unpublished because it is mid-install, was staged and
abandoned, is retired, is an internal or per-user build, or is a variant kept only
as a build input. **The directory alone tells you nothing about which.**

Two ways a package can look present but not be loadable:

- **No symlink at all** — the install exists, nothing points to it.
- **Published only under `test`** — `/share/module.8/test` is deliberately off the
  default `MODULEPATH` (see [MODULEPATH](#modulepath)), so a modulefile staged there
  is not available to users either.

The authoritative check is the module system, not the filesystem:

```bash
module avail <name>            # does any version resolve?
module load <name>/<version>   # does this exact version resolve?
```

`module avail` reports what `MODULEPATH` actually exposes, which is the same thing
a user gets. `ls /share/pkg.8/<name>` does not.

## The `SCC_<PKG>_*` variables

Existing modulefiles export a standard set of variables, and **other packages' builds
consume them**. Real examples from the corpus:

```bash
"using mpi : $SCC_OPENMPI_BIN/mpic++ ;" > user-config.jam     # boost/1.83.0
-DCMAKE_CXX_FLAGS="-I$SCC_OPENMPI_INCLUDE"                    # root/6.32.06
-DBLAS_LIBRARIES="$SCC_NVIDIA_HPC_DIR/compilers/lib/libblas.so"  # berkeleygw/4.0
gcc ... -L$SCC_CFITSIO_LIB -I$SCC_CFITSIO_INCLUDE             # cfitsio/4.4.1 test
```

The full set, from `newpkg`'s `template_modulefile.lua`:

| Variable | Points at |
|---|---|
| `SCC_<PKG>_BASE` | the package dir, `/share/pkg.8/<pkg>/<version>` |
| `SCC_<PKG>_DIR` | the install prefix, `<BASE>/install` |
| `SCC_<PKG>_BIN` | `<install>/bin` |
| `SCC_<PKG>_LIB` | `<install>/lib` |
| `SCC_<PKG>_INCLUDE` | `<install>/include` |
| `SCC_<PKG>_DATA` | `<install>/data` |
| `SCC_<PKG>_EXAMPLES` | `<install>/share/examples` |
| `SCC_<PKG>_LICENSE` | `<install>/license` by default — but most modulefiles that set it (331 of 534) repoint it at the real file |

`<PKG>` is the package name **uppercased with hyphens converted to underscores** —
`newpkg` does `${package_name^^} | sed 's/-/_/g'`. So `aocl-blas` yields
`SCC_AOCL_BLAS_DIR`, not `SCC_AOCL-BLAS_DIR`.

In the generated template only `_BASE`, `_DIR` and `_BIN` are active; the rest ship
commented out. The concrete block, as `openssl/3.0.8/notes.txt` records it:

```lua
setenv("SCC_OPENSSL_DIR",      base)
setenv("SCC_OPENSSL_BIN",      pathJoin(base,"bin"))
setenv("SCC_OPENSSL_LIB",      pathJoin(base,"lib"))
setenv("SCC_OPENSSL_INCLUDE",  pathJoin(base,"include"))

prepend_path("PATH",pathJoin(base,"bin"))
prepend_path("LD_LIBRARY_PATH",pathJoin(base,"lib"))
prepend_path("PKG_CONFIG_PATH",pathJoin(base,"lib","pkgconfig"))
prepend_path("LIBRARY_PATH", pathJoin(base, "lib"))
prepend_path("CPATH", pathJoin(base, "include"))
```

## Modulefile structure

As generated by `newpkg` and seen in `palm/25.10/modulefile.lua`:

- `help([[ ... ]])` — long description, plus the list of `SCC_*` variables provided.
- Six `whatis` fields: `Name`, `Version`, `Categories`, `Keywords`, `URL`, `Description`.
  Categories and keywords are lowercase. The first keyword is the OS tag (`alma8`), the
  second the category — `newpkg` enforces that ordering.
- A prerequisite guard block, generated from `template_prereqblock.txt`, that on `load`
  checks `isloaded()` for each declared prereq and calls `LmodError()` if one is
  missing. It emits a **different message on OnDemand hosts** (`scc-ondemand1`,
  `scc-ondemand2`), because those sessions need the module list in dependency order.
  It ends with real `prereq("mod/ver")` lines.
- `local base = pathJoin(...)`, then `base = pathJoin(base,"install")` — so `SCC_*_BASE`
  is the package dir and everything after is relative to `install/`.
- `setenv` block, then `prepend_path`. The template activates
  `prepend_path("PATH", <install>/bin)` and `prepend_path("CMAKE_PREFIX_PATH", <install>)`.

`palm/25.10` shows a real case of prepending **dependency** lib dirs, including one from
another OS generation:

```lua
prepend_path("LD_LIBRARY_PATH","/share/pkg.7/fftw/3.3.8/install/lib")
prepend_path("LD_LIBRARY_PATH","/share/pkg.8/netcdf-fortran/4.6.1/install/lib64")
```

## Site-custom Lmod functions

The SCC registers extra functions into Lmod's modulefile sandbox via
**`$LMOD_PKG/libexec/SitePackage.lua`**. Use that variable rather than a version-pinned
path — `$LMOD_PKG` tracks the running Lmod, and the RCS wiki's hardcoded
`/usr/local/lmod/lmod/libexec/...` no longer exists.

They are callable from any `modulefile.lua`. Read from the source — **four exist; the RCS
wiki documents only the first two**:

| Function | Returns | Purpose |
|---|---|---|
| `detect_simd(simd)` | the string, or `nil` | Greps `/proc/cpuinfo` for a **lowercase** SIMD string (`avx`, `avx2`, `avx512`, `fma2`). Used to refuse loading on a node lacking the instructions, or to select an alternate `install-avx2` prefix. **Only `avx` is selectable as a queue resource** (`qsub -l avx`), so it is the only value a user can act on |
| `get_java_opt()` | a JVM option string | Builds `-Xmx`, `-XX:ActiveProcessorCount`, `-XX:ParallelGCThreads`, `ForkJoinPool.common.parallelism` and `-Djava.io.tmpdir` from `NSLOTS`, node core count and node memory |
| `detect_comp_cap()` | float, `-1.0` if no GPU | GPU compute capability via `nvidia-smi --query-gpu=compute_cap`; returns `3.5` on K40m nodes whose `nvidia-smi` lacks the query. Usage: [gpu-and-cuda.md](gpu-and-cuda.md) |
| `is_ondemand()` | boolean | True when the hostname matches `scc-ondemand*` or `scc-test-pub` |

Usage:

```lua
local nslots = os.getenv("NSLOTS") or "1"      -- default "1"; 0/"" means "all cores" to OpenMP
setenv("OMP_NUM_THREADS", nslots)

-- arithmetic requires a number
local ncores = tonumber(os.getenv("NSLOTS") or "1") - 1
if ncores < 1 then ncores = 1 end

setenv("_JAVA_OPTIONS",     get_java_opt())    -- Java <= 1.8
setenv("JDK_JAVA_OPTIONS",  get_java_opt())    -- Java >= 1.9

if mode() == "load" and detect_simd("avx2") == nil then
    LmodMessage("...requires AVX2; use  -l avx2  with qsub...")
    LmodError()
end
```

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
exceeds the job's memory (OOM kill) and its core budget (the CPU-limit reaper terminates
a job whose `Rate(%)` exceeds `(cores+1)×100` after ≥5 min; see
[troubleshooting.md](troubleshooting.md)). `get_java_opt()` is the fix: it converts the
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

## Everyday commands

`module --help` lists every subcommand (note `man module` does **not** — it is nearly empty).
The ones that carry SCC-specific weight:

| Command | Why it matters here |
|---|---|
| `module spider <name>` | Finds modules **not on `MODULEPATH`** — the only way to see `hadoop` and `test` |
| `module keyword <k>` | Searches `whatis` keywords, which is what the enforced OS/category keyword ordering feeds |
| `module show <mod>` | Resolves `SCC_<PKG>_DIR` for a package whose layout you don't know |
| `module use <dir>` | Prepends, so the staging tree wins over production |
| `module --ignore-cache load <mod>` | **Load bypassing Lmod's spider cache** — required for a just-created modulefile |

**`--ignore-cache` matters when testing a new install.** Lmod caches the module tree, so a
modulefile symlink you just created may not be visible to a plain `module load`. The RCS
procedure uses `module --ignore-cache load <pkg>/<version>` when test-loading a
freshly-published module. It is also needed when loading from a non-standard module
location. Both spellings work — `--ignore-cache` and `--ignore_cache` — and RCS docs use
each in different places.

**Always load a versioned module name** (`R/4.3.1`, not `R`). An unversioned `module load`
follows whatever the current default is, so a user's job silently changes behaviour when a
new version becomes default — a documented cause of broken user jobs. This applies to
`notes.txt` prerequisite lines and `test.qsub` alike.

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

## How module use resolves conflicts

`module use` **prepends** to `MODULEPATH`, so a module present in both
`/share/module.8/test` and a production category resolves to the `test` copy for that
shell. The staging and promotion workflow that relies on this is in
[testing-and-promotion.md](../skills/scc-install-from-source/references/testing-and-promotion.md).

## When installing software

Task-specific notes for the install workflow — the facts above stand on their own.

- **The category you pick at scaffold time** decides which `/share/module.8/<category>/`
  directory the modulefile symlink goes into. `newpkg` accepts 12 of the 14 directories.
- **Set the `SCC_<PKG>_*` variables** other packages will consume, remembering the
  uppercase/hyphen-to-underscore rule. Practice: [rcs-conventions.md](../skills/scc-install-from-source/references/rcs-conventions.md).
- **`module --ignore-cache load`** is required to test a modulefile you just created — the
  cache will otherwise hide it. See [testing-and-promotion.md](../skills/scc-install-from-source/references/testing-and-promotion.md).
- **Pin versions in a modulefile's prereqs** and in `notes.txt`, for the reason given above.
- The generated prereq guard and the template's field list:
  [notes-and-modulefile-template.md](../skills/scc-install-from-source/references/notes-and-modulefile-template.md).

## Ask the tool

| Question | Command |
|---|---|
| What subcommands does Lmod have? | **`module --help`** (not `man module` — it is nearly empty) |
| What versions of X are installed? | `module avail X` |
| What does loading X actually do? | `module show X` |
| What does X tell its users? | `module help X` |
| Which site functions exist? | `grep sandbox_registration $LMOD_PKG/libexec/SitePackage.lua` — **documented nowhere else** |
| Modulefile function reference | <https://lmod.readthedocs.io/en/latest/050_lua_modulefiles.html> |

This file documents what those don't say: the `MODULEPATH` composition and its two
surprises, the 14-vs-12 category split, the `SCC_<PKG>_*` naming rule, and what the four
site functions actually do.

## Verify these facts

```bash
module --version
echo "$MODULEPATH" | tr ':' '\n'            # note module.9/rcstools; no hadoop, no test
ls /share/module.8/                         # 14 dirs
module avail gcc; module avail openmpi; module avail intel; module avail cuda
gcc --version                               # system compiler, 8.5.0, no module needed
grep -n 'category_array=' $SCC_NEWPKG_DIR/newpkg   # the 12 newpkg categories
grep -n 'PACKAGE_NAME=' $SCC_NEWPKG_DIR/newpkg     # uppercase, - -> _
grep -n 'SCC_' $SCC_NEWPKG_DIR/templates/template_modulefile.lua
grep -n 'SCC_OPENSSL' /share/pkg.8/openssl/3.0.8/notes.txt
grep -n 'prepend_path\|setenv\|whatis' /share/pkg.8/palm/25.10/modulefile.lua
ls -l $LMOD_PKG/libexec/SitePackage.lua                              # the site customizations
grep -n 'sandbox_registration' $LMOD_PKG/libexec/SitePackage.lua     # the 4 custom functions

# "installed is not the same as available" -- recount the unpublished installs.
# Both sides are case-folded: pkg.8/r/4.5.2 is published as R/4.5.2, and comparing
# case-sensitively misreports published packages as unpublished (4 of them here).
comm -23 <(cd /share/pkg.8 && ls -d */*/ | sed 's#/$##' | tr 'A-Z' 'a-z' | sort -u) \
         <(ls /share/module.8/*/*/*.lua | sed 's#/share/module.8/[^/]*/##; s#\.lua$##' \
           | tr 'A-Z' 'a-z' | sort -u) \
  | wc -l                                   # 95 of 559 as of 2026-08
```

## Further reading

| Page | Covers |
|---|---|
| <https://www.bu.edu/tech/support/research/software-and-programming/software-and-applications/modules/> | BU's user-facing module documentation: `list`, `avail`, `spider`, `help`, `show`, `load`, `unload`, `purge`. **Caveat: its example output still shows `/share/module.7/...` paths** — the command set is current, the paths are not. |
| <https://www.bu.edu/tech/support/research/software-and-programming/software-and-applications/request-software/> | The user-facing software request process that feeds installs |
| <https://lmod.readthedocs.io/> | Upstream Lmod manual. The [Lua modulefile functions](https://lmod.readthedocs.io/en/latest/050_lua_modulefiles.html) page is the one RCS names as most relevant |
| <https://www.lua.org/docs.html> | Lua reference manual |
| `$LMOD_PKG/libexec/SitePackage.lua` | **The authoritative list of site-custom functions** — read it rather than trusting any doc |
| `bu-rcs/software_installation` wiki → `Lua-Module-Tricks` | RCS's own notes on these functions. ⚠️ private wiki; see the `gh` recipe in [finding-prior-installs.md](../skills/scc-install-from-source/references/finding-prior-installs.md). Note its `SitePackage.lua` path is stale — use `$LMOD_PKG` |
| <https://www.bu.edu/tech/support/research/software-and-programming/programming/compilers/> | The four compiler families, the `icc`→`icx` change, optimization levels |
| <https://www.bu.edu/tech/support/research/software-and-programming/programming/multiprocessor/> | OpenMP and MPI compilation |
| <https://www.bu.edu/tech/support/research/software-and-programming/programming/tuning-and-best-practices/> | Performance guidance (note: carries **no** `-march` advice — that is RCS convention, see [rcs-conventions.md](../skills/scc-install-from-source/references/rcs-conventions.md)) |
