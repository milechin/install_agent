# Build failures — compile, link, and the wrong library at runtime

What this covers: a build that fails on **your code and its dependencies**. **General SCC
facts**, applicable to any compile, not just an install.

The companion file is [job-failures.md](job-failures.md), which covers the *scheduler*
layer: a job killed by a reaper, exit 137, `Eqw`, memory accounting. If the compiler
printed the error, you are in the right place; if the job vanished without one, you are not.

## Where the procedure lives

The troubleshooting procedure is on the wiki ([wiki.md](wiki.md) says how to read it), in the
**"Troubleshooting builds"** section at the bottom of each build page:

- `Building-Software-With-CMake`
- `Building-Software-With-Gnu-"configure"`

Between them they cover: reading the first error and what common messages mean; checking
what the build actually linked (a missing optional dependency prints no error); matching
dependency versions to each other; a release too new for the platform (a version
*ceiling*); `lib` vs `lib64`; a CMake `;`-list reaching the link line; and a dependency
module that breaks the build tools (fixed by passing it by explicit path).

Read the section for the build system in use before diagnosing a failure.

## Worked case: a dependency module that hangs `configure`

The wiki explains the mechanism. This is the reproduced example behind it.

`gawk` links `libgmp`. Putting **`gmplib/6.3.0`**'s `libgmp.so.10.5.0` ahead of the system
copy makes an autoconf `configure` **hang forever**: it spins re-executing itself through
`configure.lineno` and never writes `config.log`. No error, no output, full CPU.

```bash
# reproduces with no modules, no login shell, nothing else:
LD_LIBRARY_PATH=/share/pkg.8/gmplib/6.3.0/install/lib ./configure   # never finishes
```

`gawk` still *works*: `gawk 'BEGIN{x=2^53; printf "%d", x+1}'` prints the right answer. It
fails only in the way autoconf's `LINENO` probe depends on, so the symptom is a silent hang.

**It is the version, not the package — and "the one that works" may be the wrong build.**
Two `gmplib` modules are published and they are not interchangeable:

| module | tree | ships | autoconf configure |
|---|---|---|---|
| `libraries/gmplib/6.3.0` | `/share/pkg.8` — alma8 | `libgmp.so.10.5.0` | **hangs** |
| `utilities/gmplib/6.2.1` | `/share/pkg.7` — **CentOS 7** | `libgmp.so.10.4.1` | works |

A bare `module load gmplib` resolves to 6.3.0, the one that hangs. Switching to 6.2.1
makes the symptom disappear and silently builds against a CentOS 7 library on an alma8
node. A case study did that, documented the `pkg.7` caveat, and still ended up with a worse
install than production's, which uses 6.3.0 by explicit path. Fix the mechanism, not the
version.

To spot the class: if a build hangs or misbehaves in a way that makes no sense, check
whether a loaded dependency ships a library the toolchain itself uses.

## The platform's limits

```bash
rpm -q openssl gcc glibc          # what the OS ships (read-only query)
gcc --version                     # 8.5.0 system compiler; newer via module
```

A release that needs OpenSSL 3 fails on this OS's OpenSSL 1.1 (there is no root to upgrade
it). That failure looks like:

```
lib/vtls/openssl.c:94:6: error: #error "OpenSSL 3.0.0 or later is required"
```

## When installing software

Task-specific notes for the install workflow — the facts above stand on their own.

- **Verify the linkage after the build**, not just that it built; the wiki's "Troubleshooting
  builds" sections show how ([wiki.md](wiki.md)).
- **Derive dependency versions from upstream**, then check the platform can satisfy them.
- **Keep the full build log** and read the *first* error.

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

# both gmplib modules, and which tree each resolves to
readlink -f /share/module.8/*/gmplib/*.lua
```

## Further reading

- [job-failures.md](job-failures.md) — the job died rather than the compile
- [wiki.md](wiki.md) — the wiki pages that hold the troubleshooting procedure
- [lmod.md](lmod.md) — module naming, `SCC_<PKG>_*`, modulefile anatomy
- [mpi-and-openmp.md](mpi-and-openmp.md) — compiler/MPI pairing and load order
