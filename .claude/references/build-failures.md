# Build failures — compile, link, and the wrong library at runtime

What this covers: a build that fails on **your code and its dependencies** — a header
that isn't found, a symbol that won't resolve, a library version the platform can't
satisfy, or a binary that runs against a different `.so` than you intended. **General
SCC facts**, applicable to any compile, not just an install.

The companion file is [job-failures.md](job-failures.md), which covers the *scheduler*
layer: a job killed by a reaper, exit 137, `Eqw`, memory accounting. If the compiler
printed the error, you are in the right file; if the job vanished without one, you are
not.

## The failure that does not print an error

Start here, because it is the expensive one. A missing **optional** dependency usually
does not fail the build. CMake and autotools are designed to degrade: the feature is
disabled, configure reports success, everything links, every test passes, and the
capability is simply absent. A case study produced a complete, working install whose
only defect was that it had silently bound to the OS copy of a library instead of the
module — no error, at any stage.

So the check is not "did it build" but "did it link what I intended":

```bash
readelf -d <install>/lib*/lib<pkg>.so* | sed -n 's/.*NEEDED.*\[\(.*\)\]/\1/p' | sort
```

Read that list against the modules you loaded. Two things to look for:

- **A soname you do not recognise, in a system path.** `libxml2.so.2` is AlmaLinux's;
  the module ships `libxml2.so.16`. Getting the OS one means the module was never
  found, whatever configure said.
- **A soname whose version digits are wrong.** `libarrow.so.1900` where you loaded
  `arrow_cpp/22.0.0` means the wrong module was in the environment at link time.

Compare against a previous version of the same package, or against a related install,
before concluding a difference is fine.

## Matching dependency versions to each other

Modules are built against particular versions of *other* modules. Loading `netcdf` and
`hdf5` that disagree produces a link error at best and a runtime crash at worst. Ask
what an existing module was actually built against rather than assuming:

```bash
ldd /share/pkg.8/netcdf/4.9.2/install/lib/libnetcdf.so | grep -i hdf5
readelf -d /share/pkg.8/<pkg>/<ver>/install/lib*/lib*.so | grep NEEDED
grep -iE 'module load|configure|cmake' /share/pkg.8/<pkg>/<ver>/notes.txt
```

The `notes.txt` line is often the quickest answer: it records the exact `module load`
line the installer used. See [lmod.md](lmod.md) for how modules are named and
[finding-prior-installs.md](../skills/scc-install-from-source/references/finding-prior-installs.md)
for searching the corpus.

## A dependency module can break the build *tools*

`LD_LIBRARY_PATH` applies to everything the build runs, not just to what it links.
A module that ships a library the toolchain itself uses will shadow the system copy
for `awk`, `sed`, `make` and the shell — and the symptom will look nothing like a
library problem.

**The fix, first, because it is general.** Use the dependency by **explicit path** at
build time rather than putting it on the build's `LD_LIBRARY_PATH`:

```bash
DEP=/share/pkg.8/<dep>/<ver>/install
CPPFLAGS="-I$DEP/include" LDFLAGS="-L$DEP/lib" \
PKG_CONFIG_PATH="$DEP/lib/pkgconfig" \
./configure --with-<dep>-prefix=$DEP
```

The module still belongs in the modulefile's `prereq` and its lib dir still belongs
on the *runtime* `LD_LIBRARY_PATH` — this is only about the build environment.

A minority of installs are built this way: they list dependencies as prerequisites
and then never run `module load` at all, setting `DEP=<install path>` and passing
`-I`/`-L`/`--with-<x>-prefix` instead. The notes rarely say why, so the recipe only
reads as deliberate once you have hit the failure below. Find them:

```bash
cd /share/pkg.8
grep -LI 'module load' */*/notes.txt | head        # recipes that load nothing
grep -lI 'with-lib.*-prefix' */*/notes.txt | head  # ...and pass explicit prefixes
```

**Worked case, reproduced from a single variable.** `gawk` links `libgmp`. Putting
**`gmplib/6.3.0`**'s `libgmp.so.10.5.0` ahead of the system copy makes an autoconf
`configure` **hang forever**: it spins re-executing itself through `configure.lineno`
and never writes `config.log`. No error, no output, full CPU.

```bash
# reproduces with no modules, no login shell, nothing else:
LD_LIBRARY_PATH=/share/pkg.8/gmplib/6.3.0/install/lib ./configure   # never finishes
```

The cruel part: `gawk` still *works*. `gawk 'BEGIN{x=2^53; printf "%d", x+1}'` prints
the right answer. It fails only in the way autoconf's `LINENO` probe depends on, so
you get a silent hang instead of a diagnostic.

**It is the VERSION, not the package — and "the one that works" may be the wrong
build.** Two `gmplib` modules are published, and they are not interchangeable:

| module | tree | ships | autoconf configure |
|---|---|---|---|
| `libraries/gmplib/6.3.0` | `/share/pkg.8` — alma8 | `libgmp.so.10.5.0` | **hangs** |
| `utilities/gmplib/6.2.1` | `/share/pkg.7` — **CentOS 7** | `libgmp.so.10.4.1` | works |

A bare `module load gmplib` resolves to 6.3.0, the one that hangs. Switching to
6.2.1 makes the symptom disappear — and silently builds against a CentOS 7 library
on an alma8 node. **Do not take that trade.** A case study did, documented the
`pkg.7` caveat, and still ended up with a worse install than production's, which uses
6.3.0 by explicit path. Fix the mechanism, not the version.

Check what you are about to depend on before treating a version swap as a fix:

```bash
readlink -f /share/module.8/*/<dep>/<ver>.lua    # which tree does this module point at?
```

**How to spot the class, not just this instance:** if a build hangs or misbehaves in
a way that makes no sense, check whether a loaded dependency ships a library the
toolchain uses.

```bash
for t in awk gawk sed make m4 perl; do printf '%-6s ' $t; ldd $(command -v $t) 2>/dev/null \
  | awk '{print $1}' | tr '\n' ' '; echo; done          # what the build tools link
ls /share/pkg.8/<dep>/<ver>/install/lib*/            # what the module would shadow
```

## Version floors *and* ceilings

Deriving dependency versions from upstream is right (see
[upstream-recipes.md](../skills/scc-install-from-source/references/upstream-recipes.md)),
and it routinely surfaces a platform limit that no recipe mentions. Both directions are
real:

- **Floor** — the package needs something newer than what is loaded. Usually a clear
  error naming a minimum.
- **Ceiling** — the *newest* upstream release needs something newer than the cluster
  has. This one is easy to walk into precisely because taking the latest version feels
  safest.

```
lib/vtls/openssl.c:94:6: error: #error "OpenSSL 3.0.0 or later is required"
```

That is a ceiling: AlmaLinux 8's OpenSSL is older, there is no root to upgrade it, and
the fix is to step *back* to the last release that supports the platform — not to
patch around it. Check what the system provides before picking a version:

```bash
rpm -q openssl gcc glibc          # what the OS ships (read-only query; rpm -i needs root)
gcc --version                     # 8.5.0 system compiler; newer via module
module avail <dep>                # what the cluster offers
```

## Reading the actual error

Compile logs bury the first real error under thousands of lines. The first one is the
only one that matters — everything after is usually a consequence.

```bash
grep -nE 'error:|fatal error:|Error [0-9]' build/build.log | head -5
grep -B5 'collect2: error' build/build.log | grep -iE 'undefined reference|cannot find'
```

| Message | Usually means |
|---|---|
| `fatal error: foo.h: No such file` | include dir missing — the dependency's `-I` or a missing `*-devel`-equivalent module |
| `undefined reference to 'foo'` | library not on the link line, or wrong version — check order and `-l` flags |
| `cannot find -lfoo` | the `.so`/`.a` is not in any `-L` path |
| `cannot open shared object file` at **runtime** | `LD_LIBRARY_PATH` incomplete — the modulefile must prepend the dependency's lib dir |
| `GLIBCXX_3.4.x not found` | built with a newer `gcc` than the one loaded at runtime; the modulefile needs the same `gcc` module as the build |
| `version 'GLIBC_2.xx' not found` | built against a newer OS than the target node — rebuild here, do not copy binaries in |

## `lib` vs `lib64`, and cmake lists

Two mechanical traps that account for a surprising share of link failures here.

**Different build systems choose different libdirs.** Autotools defaults to `lib`,
cmake commonly installs to `lib64`. A package that vendors several dependencies ends up
with both, and the ones in `lib64` are invisible to a link line that only names `lib`:

```bash
ls $INSTALL_DIR/lib $INSTALL_DIR/lib64 2>/dev/null
# pass BOTH, and both pkgconfig dirs
-L$INSTALL_DIR/lib -L$INSTALL_DIR/lib64
export PKG_CONFIG_PATH=$INSTALL_DIR/lib/pkgconfig:$INSTALL_DIR/lib64/pkgconfig
```

**A cmake list is semicolon-separated, and it leaks.** If a `;`-joined list reaches a
shell or a link line unquoted, `ld` treats the whole thing as one filename:

```
/usr/bin/ld: cannot find /path/libwebp.a;/path/libsharpyuv.a: No such file or directory
```

Both files existed. The error is the `;`, not a missing library. This shows up when a
module ships **only static archives** — some do, with no `.so` at all — so check what
a dependency actually provides before assuming a shared library exists:

```bash
ls /share/pkg.8/<dep>/<ver>/install/lib*/ | grep -E '\.(so|a)'
```

## Ask the tool

```bash
readelf -d <file> | grep NEEDED       # what a binary asks the loader for
ldd <file>                            # ...and what it resolves to HERE (needs the env loaded)
nm -D --defined-only <lib> | grep <sym>   # does this library actually define the symbol
pkg-config --libs --cflags <name>     # what the build system will be told
ldconfig -p | grep <lib>              # what the system loader knows about
```

`ldd` needs the module environment loaded to be meaningful — a bare binary that links
an SCC module fails with `cannot open shared object file`, and so does the production
install of the same package. That is not a defect.

## When installing software

- Verify the linkage after the build, not just that the build succeeded. A missing
  optional dependency subtracts capability silently.
- Derive dependency versions from upstream, then check the platform can satisfy them.
  The newest release is not automatically the right one.
- When a build vendors dependencies, expect `lib` and `lib64` to both be in play, and
  pass both everywhere.
- Put the dependency lib dirs the binary actually needs into the modulefile's
  `LD_LIBRARY_PATH`, or the module works for you and fails for users.
- Keep the full build log — `$ROOT/build/build.log` — and read the *first* error.

## Verify these facts

```bash
# lib/lib64 both occur in the corpus
ls -d /share/pkg.8/*/*/install/lib64 2>/dev/null | wc -l
ls -d /share/pkg.8/*/*/install/lib   2>/dev/null | wc -l

# static-only modules exist: some install dirs ship .a with no .so
for d in /share/pkg.8/webp/*/install/lib*; do ls "$d" 2>/dev/null | grep -qE '\.so' || echo "static-only: $d"; done

# the system compiler and OpenSSL the platform is stuck with
gcc --version | head -1
rpm -q openssl
```

## Further reading

- [job-failures.md](job-failures.md) — the job died rather than the compile
- [lmod.md](lmod.md) — module naming, `SCC_<PKG>_*`, modulefile anatomy
- [mpi-and-openmp.md](mpi-and-openmp.md) — compiler/MPI pairing and load order
