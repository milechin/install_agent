# RCS conventions

> **This file is convention, not fact.** Everything here is a practice RCS staff follow,
> not a property of the system. The other references in this directory describe what the
> SCC *is*; this one describes how we choose to use it. Where a convention conflicts
> with observed reality, reality wins — and this file needs updating.
>
> Where a convention is unevenly followed in the corpus, the measured share is given, so
> you can weigh it honestly rather than treat every line here as universal.

Where the wiki states a practice, this file points to it instead of repeating it ([wiki.md](../../../references/wiki.md) says how to read the wiki).

The binding workflow rules — approve every step, write scope, no privileged installs,
deletes need approval — are **not** here. They live in `SKILL.md` and are mandatory.

## Not conventions — enforced limits

Three things that look like practice but are mechanically enforced. Treat them as hard:

- **Parallelism must not exceed `$NSLOTS`.** A compute-node reaper terminates jobs that
  overshoot their core budget, so `make -j$NSLOTS` is a requirement, not politeness. The
  exact threshold and the grace period are in
  [job-failures.md](../../../references/job-failures.md).
- **Builds on login nodes get killed** once they exceed 15 minutes of CPU time *and* 25% of
  their lifetime.
- **A GPU not in `$CUDA_VISIBLE_DEVICES` must not be touched**, and requested GPUs left
  idle for 2 hours cause job termination.

Thresholds and sources: [job-failures.md](../../../references/job-failures.md) and
<https://www.bu.edu/tech/support/research/system-usage/running-jobs/process-reaper/>.

## Job sizing

- **Set `-l h_rt` deliberately for a build.** The default is 12 hours, and the corpus
  documents multi-hour builds. Losing a 10-hour compile to a default limit is avoidable.
- **Size memory from evidence, not guesswork** — but read the right field. `qacct -j
  <jobID>`'s `maxvmem` is **virtual** memory and is not a reliable measure; prefer
  `ru_maxrss` (kB) when the accounting captured the whole process tree, otherwise `mem`
  (`mem / cpu` ≈ average GB). Details and the caveats:
  [job-failures.md](../../../references/job-failures.md).
- **Keep caches off `$HOME`.** pip and conda caches are the documented cause of users
  exhausting their home quota — redirect them to `$TMPDIR` (`CONDA_PKGS_DIRS`,
  `PIP_CACHE_DIR`). Figures: [scc-environment.md](../../../references/scc-environment.md).

## Compiler and architecture flags

The compute nodes are heterogeneous. A binary tuned for the machine it was built on may
fault on an older node.

- **Portable baseline flags** (`-march=sandybridge -mtune=intel`, never `-march=native`), the
  usual `CFLAGS`/`CXXFLAGS`/`CPPFLAGS`/`LDFLAGS`, and the gcc RPATH trick are on the wiki's
  `Building-Software-With-CMake` and `Building-Software-With-Gnu-"configure"` pages, under
  "Compiler flags". For NVIDIA compilers the equivalent is `-tp=sandybridge`. BU's public
  [compilers](https://www.bu.edu/tech/support/research/software-and-programming/programming/compilers/)
  and
  [tuning](https://www.bu.edu/tech/support/research/software-and-programming/programming/tuning-and-best-practices/)
  pages document optimization levels but give **no** architecture-flag guidance.
  Some builds inject `-march=native` themselves and it must be actively suppressed —
  `berkeleygw/4.0` sets `CFLAGS` explicitly for exactly this reason: *"Set CFLAGS otherwise
  fftw will sneak in a `-march=native` flag."*
- **Give CUDA an explicit architecture list** rather than letting it detect the build
  host — `-DCMAKE_CUDA_ARCHITECTURES="60;70;80;90"`, or `-gpu=ccall` for NVHPC. Details and
  the capability table: [gpu-and-cuda.md](../../../references/gpu-and-cuda.md).
- **Match the MPI module to the compiler** and mind module load order, since some modules
  set `CC`/`CXX`. Both in [mpi-and-openmp.md](../../../references/mpi-and-openmp.md).
- **Prefer `nvidia-hpc` over the legacy `pgi` module**, and be aware that
  `intel/2023.1`+ dropped `icc`/`icpc`/`ifort` in favour of `icx`/`icpx`/`ifx` — an
  upstream build script naming `icc` needs adjusting.
- **Mind module load order.** Some modules set `CC`/`CXX`; `root/6.32.06` loads `llvm`
  before `gcc` and `openmpi` for this reason, and `boost/1.83.0` explicitly `unset`s
  `CC`/`CXX` so MPI wrappers aren't used for everything.

## RCS-internal tools (`rcstools` category)

`newpkg` does not accept `rcstools` as a category. The workaround is on the wiki, in step 12
of `Basics: How to Install a Software Module (Basics)`: scaffold with `utilities`, correct
the `whatis("Categories: ...")` line, and publish the symlink under
`/share/module.8/rcstools/<name>/`. `rcstools` is not on the default `MODULEPATH`.

## Modulefile

The `SCC_<PKG>_*` set, the `lib64` change, the license/examples/data variables and the run-time
environment variables are in step 8 of the wiki's Basics page; the variable table is on
`Lmod-and-the-SCC-Module-Tree`.

- **Prepend dependency library directories**, not just the package's own — if the binary
  links an SCC-installed library, its `lib` dir belongs on `LD_LIBRARY_PATH`.
  `palm/25.10/modulefile.lua` is the worked example.
- **Declare real prereqs** at `newpkg` time so the generated guard is meaningful.
- For a conda-env install, **set `CONDA_ENVS_PATH`** so users can `conda activate` by
  bare name. Example: `/share/pkg.8/tesmall/2.0.8/modulefile.lua`.
- **Prefer `is_ondemand()` over hardcoded hostname checks.** The generated prereq guard
  still compares against `scc-ondemand1`/`scc-ondemand2` literally; the site function also
  covers `scc-test-pub`. See [lmod.md](../../../references/lmod.md) and the wiki's `Lua-Module-Tricks`.

## Man pages

**Symlink `man` if the install only created `share/man`**, and **never set `MANPATH`** —
with the symlink, man pages are found automatically:

```bash
cd $INSTALL_DIR && ln -s share/man man
```

## Python and conda

Venv over conda for programs, wrapper scripts named like the program, and the `LmodMessage`
fallback are documented on the wiki's `Python-Software` page. Shape and worked examples:
[install-styles.md](install-styles.md).

## Licenses

**Copy the upstream `LICENSE` / `COPYING` / `Copyright.txt` into `$INSTALL_DIR`** and
point `SCC_<PKG>_LICENSE` at it. *Done in roughly a third of installs* — the most widely
followed of the conventions measured here. Where upstream ships no license file, say so in
`notes.txt` rather than leaving it silent (`casa/6.7.0` does).

For a container, the license usually has to be extracted from inside the image — see
[containers-singularity.md](../../../references/containers-singularity.md).

## Permissions

Installed files should be world-readable and owner-writable, executables
world-executable. The commands are in step 6 of the wiki's Basics page.

Honest note on prevalence: **almost no notes record a recursive permission command**, and
the `chmod` calls that do appear are mostly `chmod +x` on individual wrapper scripts.
Recursive permissions are an RCS rule carried in `SKILL.md` and the `scc-build` agent
rather than something the corpus demonstrates. A handful of installs spell out the
reasoning — it *"protects the central software installation so other users cannot
accidentally modify or corrupt files."* Find them with:

```bash
grep -lIi 'accidentally modify or corrupt' /share/pkg.8/*/*/notes.txt
```

## Writing notes.txt

**Write it as a transcript, not a clean recipe.** This is the convention most easily lost by
trying to be tidy, and the one RCS states a bar for explicitly. RCS states the bar
directly: *"Another RCS staffer should be able to duplicate the successful install using
notes.txt."* It is the historical record of what actually happened, read by whoever
rebuilds this package in two years. Record:

- **Failed attempts and why they failed** — "py 3.12 causes a string processing error, so
  use 3.10.12" saves the next person the same day of work.
- **Dead ends and workarounds**, with upstream bug links where they exist.
- **Build durations** — "takes a LOOONG time (multiple hours)", "~1.25 hours" — so the
  next person budgets a job correctly.
- **Test results verbatim**, including accepted failures and the reasoning for accepting
  them: *"21 tests failed. Many were due to timeouts. I think this is ok."*
- **Anything host- or hardware-specific** about how it was built.

A sanitized recipe with the failures removed looks more professional and is worth much
less. The template's `Post install > Tests` section is where the test transcript goes.

Structure and the four `MODULE_DIR`/`INSTALL_DIR`/`SRC_DIR`/`BUILD_DIR` variables:
[notes-and-modulefile-template.md](notes-and-modulefile-template.md).

### Anti-patterns visible in older notes — don't copy them

- **Signed/expiring download URLs pasted verbatim** (`?Expires=…&Signature=…`). Record
  the *download page* and the steps to get the file, plus a checksum. `cellranger/9.0.1`
  has a URL that expired in 2025.
- **Duplicated stanzas** left from copy-paste editing (`cd DIST;` twice).
- **Absolute paths where a variable already exists** — use `$INSTALL_DIR`, not
  `/share/pkg.8/<pkg>/<ver>/install`, inside the recipe body. (The variable *definitions*
  at the top are deliberately absolute, so the file is copy-paste reproducible.)
- **Placeholder sections left empty** when there is something to say. `find_qsub.py`
  parses `INSTALLER:` and `INSTALLED:` out of `notes.txt` for the test report — empty
  fields become empty report columns.

## Testing

The `test.qsub` rules, helper scripts and what PkgAutoTest checks are on the wiki's
`Writing-Software-Tests`; testing through the staging tree is step 11 of the Basics page.
Two practices from this file's own corpus reading:

- **Partial test-suite failures may be accepted** when they are understood — timeouts,
  missing optional data files, known upstream bugs. Record which tests failed and why the
  failure is acceptable. Do not quietly drop them.
- **Fill in `test/test.qsub`** rather than leaving the `xyz/0.0.0` template stub.

## Containers

Where to build, where each file goes, cleanup and the wrapper script are on the wiki's
`Installing-a-module-inside-of-a-Singularity-container`. One practice that page does not
state:

- **Prefer `scc-singularity` over raw `singularity`** for `exec`/`run`/`shell`: it
  supplies the SCC bind list, `-e`, `--nv` on GPU nodes, and the six forwarded
  environment variables. Use `--scc-preview` to see the command it would run. Older notes
  contain long hand-written `-B` lists because they call `singularity` directly; there is
  no need to copy those.

## Dependencies

- **Prefer an existing SCC module** over building a dependency from source, and over any
  system library, for reproducibility.
- When a dependency must be built and is used only by this package, install it into
  `$INSTALL_DIR/third-party` rather than polluting the main prefix (10 installs do this).
- Record the exact `module load` lines in the `Prerequisites` section of `notes.txt`, and
  make sure they match the modulefile's `prereq()` lines.

## Ask the tool

**Nothing in this file is obtainable from a command** — that is what distinguishes it from
the other references. These are choices RCS has made, not properties of the system. The
closest thing to an authority is the corpus itself and the RCS wiki:

| Question | Where |
|---|---|
| Do installs actually follow this? | the recipes in [finding-prior-installs.md](finding-prior-installs.md) |
| What does RCS say in its own words? | the wiki clone — [wiki.md](../../../references/wiki.md) |
| Is this convention still current? | prefer recent `notes.txt` files; conventions drift |

## Further reading

Useful both for checking whether a convention here still matches BU policy, and for
citing a page to the user when explaining why something is done a certain way:

| Page | Relevant to |
|---|---|
| <https://www.bu.edu/tech/support/research/system-usage/running-jobs/process-reaper/> | The `-j$NSLOTS` and login-node rules above |
| <https://www.bu.edu/tech/support/research/system-usage/running-jobs/best-practices/> | What login nodes may be used for |
| <https://www.bu.edu/tech/support/research/system-usage/using-file-system/file-permissions/> | Permissions on shared installs |
| <https://www.bu.edu/tech/support/research/system-usage/using-file-system/storage-quotas/> | Keeping caches out of `$HOME` |
| <https://github.com/bu-rcs/software_installation/wiki> | RCS's own software-installation wiki, including the Singularity page linked from every generated `notes.txt`. ⚠️ **404 anonymously** — needs BU org access |
| <https://github.com/bu-rcs/newpkg> | The scaffolding tool. ⚠️ **404 anonymously**; read `$SCC_NEWPKG_DIR/` instead |
| <https://github.com/bu-rcs/PkgAutoTest> | The test harness |
