# Install styles found in /share/pkg.8

What this covers: the install *shapes* present in the corpus of prior installs, with rough
frequencies, so you can recognize which one you are dealing with, plus the compiled-build
mechanics. The skill is named "from source", but a plain compile is a minority of installs.
**Facts only.**

Split out into their own references:

| Situation | Reference |
|---|---|
| Python, R, Perl, MATLAB, conda/venv, wrapper scripts | [language-ecosystems.md](../../../references/language-ecosystems.md) |
| MPI / OpenMP builds and placement | [mpi-and-openmp.md](../../../references/mpi-and-openmp.md) |
| CUDA / GPU builds | [gpu-and-cuda.md](../../../references/gpu-and-cuda.md) |
| Singularity containers | [containers-singularity.md](../../../references/containers-singularity.md) |

## How common is each shape?

Ranked by how often the marker appears in the corpus, most to least. Bands rather than
counts, because the exact numbers move with every install — **run the recipes in
[finding-prior-installs.md](finding-prior-installs.md) for current figures.** A file can
match several rows: a cmake build that also pip-installs a helper counts in both.

| Shape / marker | Roughly |
|---|---|
| unpacks or writes directly into `install/` (`-C $INSTALL_DIR`, `cd $INSTALL_DIR`) | ~2 in 5 |
| copies an upstream license into the install tree | ~1 in 3 |
| mentions `cmake` | ~1 in 5 |
| `configure --prefix` (autotools) | ~1 in 7 |
| `make -j` | ~1 in 9 |
| `pip install` | ~1 in 10 |
| singularity (real commands) | ~1 in 12 |
| `venv` / `virtualenv`, `-march=sandybridge` | ~1 in 20 |
| `module load cuda` or `--nv` | ~1 in 30 |
| `conda create`, a `third-party` sub-prefix | ~1 in 50 |
| `R CMD INSTALL` | a handful |

The ordering is the durable part: a plain compile is a minority, unpack-into-`install/` is
the single most common shape, and containers and conda are real but uncommon.

## Autotools

```bash
cd $SRC_DIR
./configure --prefix=$INSTALL_DIR [options]
make -j$NSLOTS
make install
```

Some projects use a non-standard configure script name or invocation (`./Configure` for
OpenSSL, `./setup` for DIRAC wrapping cmake). `./autogen.sh` is needed first when
upstream ships no `configure`.

## CMake

Out-of-tree, with `build/` as the build dir:

```bash
cmake -B$BUILD_DIR -S$SRC_DIR \
  -DCMAKE_INSTALL_PREFIX=$INSTALL_DIR \
  -DCMAKE_BUILD_TYPE=Release
make -C $BUILD_DIR
make -C $BUILD_DIR install
```

or `cd $BUILD_DIR && cmake [opts] $SRC_DIR/<proj>`. `cmake` is a module
(`module load cmake`), not a default binary. `ccmake` exists for inspecting or fixing a
configured cache when a flag did not take.

## Prebuilt binary tarball

No compile at all — upstream ships binaries, and the package dir is just a home for them:

```bash
cd $INSTALL_DIR
tar xvf ../DIST/<archive> -C .
mv <upstream-dir-name> bin       # so PATH picks up $INSTALL_DIR/bin
```

The modulefile then only needs `PATH` and the `SCC_*` variables. Recognizable in
`notes.txt` by a comment like "this is a collection of precompiled binaries".

## Unpack-into-install where the source is required at runtime

Some packages compile user code against their own tree at run time, so `src/` cannot be
a throwaway staging area — the source has to live under `install/`. OpenFOAM is the
worked example: simulations are C++ sources that `#include` parts of the distribution,
so the tree is unpacked into `install/` and built in place.

## Container

See [containers-singularity.md](../../../references/containers-singularity.md). The install artifact is a
`.sif` under `install/bin/` plus a wrapper script per user-facing executable.

## lib vs lib64

Some build systems install libraries to `lib64` rather than `lib`. Both the `SCC_*_LIB`
variable and the `LD_LIBRARY_PATH` entry must follow, and CMake builds should have the
template's `CMAKE_PREFIX_PATH` line uncommented (`glfw/3.3.7` is the worked example):

```lua
setenv("SCC_GLFW_LIB",  pathJoin(base,"lib64"))
prepend_path("LD_LIBRARY_PATH", pathJoin(base,"lib64"))
prepend_path("CMAKE_PREFIX_PATH", base)
```

## Third-party dependencies built inside a package

When a dependency has no module and is needed only by this package, the corpus builds it
into a sub-prefix:

```bash
./configure --prefix=$INSTALL_DIR/third-party
...
export PKG_CONFIG_PATH=$INSTALL_DIR/third-party/lib/pkgconfig:$PKG_CONFIG_PATH
export LD_LIBRARY_PATH=$INSTALL_DIR/third-party/lib:$LD_LIBRARY_PATH
export CMAKE_PREFIX_PATH=$INSTALL_DIR/third-party:$CMAKE_PREFIX_PATH
```

Each of the three variables is consumed by a different mechanism (pkg-config,
the runtime linker, cmake's `find_package`), so a later stage that needs all three needs
all three exported.

## Parallel builds

`make -j$NSLOTS` (`$NSLOTS` = slots granted; see
[sge-job-settings.md](../../../references/sge-job-settings.md)).

**Not every build is `-j`-safe.** Two documented cases in the corpus: `root/6.32.06`
("parallel builds seem to easily break" — built serially), and `openssl/3.0.8`
(`make -j 1`). Both notes describe the failure as intermittent rather than deterministic,
which is what makes it easy to misread as an unrelated build error.

**Do not exceed `$NSLOTS`.** A reaper on the compute nodes terminates any job that
overshoots its core budget — the build is lost, not merely slowed — and the headroom it
allows is far too small to absorb a hardcoded count. So `-j$NSLOTS` is fine and a
hardcoded larger one is a real risk. Threshold and grace period:
[job-failures.md](../../../references/job-failures.md). This applies to every parallelism knob, not just `make -j`:
`OMP_NUM_THREADS`, `ctest -j`, `./b2 -j`, `./Allwmake -j`. Some build systems take the count
their own way (`./b2 -j8`, `./Allwmake -q -j 24`, `ctest -j 4`) — each of those needs to fit
inside the slot budget. Reaper thresholds: [job-failures.md](../../../references/job-failures.md).

**Long builds need `-l h_rt`.** The default wall clock is 12 hours; `root/6.32.06`
records "multiple hours" and `openfoam/13` "~1.25 hours" for a single component.

## Ask the tool

> ⚠️ **Man pages and `--help` for module-provided software only exist once the module is
> loaded.** Module-supplied man pages live under the package's own tree and reach `MANPATH`
> only via the modulefile, so `man mpirun` on a bare shell returns *"No manual entry"* while
> after `module load openmpi` it resolves to `$SCC_OPENMPI_DIR/share/man/man1/mpirun.1`
> (verified). The same mechanism applies to `conda`, `ccmake` and anything else a module
> provides — so check whether the module is loaded before concluding a tool is undocumented.

| Question | Command |
|---|---|
| CMake options for this project | `cmake --help`, `ccmake <build-dir>` to inspect a configured cache |
| Autotools options for this project | `./configure --help` in the unpacked source |
| Which cmake versions are installed? | `module avail cmake` |
| How common is a given shape today? | the recipes in [finding-prior-installs.md](finding-prior-installs.md) |

This file documents what those don't say: which shapes actually occur here and in what
proportion, the `third-party` sub-prefix pattern, and that exceeding `$NSLOTS` is enforced.

## Verify these facts

```bash
cd /share/pkg.8
grep -lIiE 'configure --prefix'   */*/notes.txt | wc -l
grep -lIi  'cmake'                */*/notes.txt | wc -l
grep -lIiE 'third-party|third_party'      */*/notes.txt | wc -l
grep -hoIiE 'chmod [-A-Za-z0-9+=,ugoa]+'  */*/notes.txt | sort | uniq -c | sort -rn
grep -n 'easily break' /share/pkg.8/root/6.32.06/notes.txt   # the -j-unsafe note
module avail cmake
```

## Further reading

| Page | Covers |
|---|---|
| <https://www.bu.edu/tech/support/research/software-and-programming/> | BU's software & programming documentation root |
| <https://www.bu.edu/tech/support/research/software-and-programming/programming/compilers/> | Compiler families and optimization levels |
| <https://cmake.org/cmake/help/latest/guide/tutorial/index.html> | CMake tutorial, as cited by RCS |
| `bu-rcs/software_installation` wiki → `Building-Software-With-CMake`, `Building-Software-With-Gnu-"configure"` | Build case studies (`glfw/3.3.7`) |

⚠️ The wiki pages are in a **private** repo — read them with the `gh` recipe in
[finding-prior-installs.md](finding-prior-installs.md).
