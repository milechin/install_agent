# Finding prior installs

What this covers: how to search the 546 completed installs under `/share/pkg.8`. They
are the most detailed record of SCC practice available — a prior version of the same package, or a
package that solved the same problem, beats any generalization in these references.

Every recipe below is meant to be run as written.

## Bound the glob — this matters

```bash
grep -r <pattern> /share/pkg.8            # ✗ exceeds 120s; walks every install/ tree
grep -lI <pattern> /share/pkg.8/*/*/notes.txt   # ✓ 0.9s
```

`grep -r` descends into hundreds of installed software trees. `--include=notes.txt` does
**not** save you — it filters what is *matched*, not what is *walked*. Always address the
files by glob: `/share/pkg.8/*/*/notes.txt` (546 files) or `/share/pkg.8/*/*/modulefile.lua`
(549 files). Modulefile symlinks under `/share/module.8/*/*/*.lua` are also fast (~2s).

## Find by name

```bash
ls -d /share/pkg.8/<pkg>                  # does it exist at all?
ls -d /share/pkg.8/<pkg>*                 # near-name matches
ls -1 /share/pkg.8/<pkg>/                 # every installed version
ls -dt /share/pkg.8/<pkg>/*/              # versions, newest first by mtime
```

**Read the most recent prior version's `notes.txt` before anything else.** It carries
the exact prerequisites, compiler choice, configure flags, and known failures for this
software on this cluster. `newpkg` itself reads the latest prior modulefile to pre-fill
category, description, URL and keywords.

**But: prior art is the best guide to SCC *conventions* and the worst guide to
*dependency versions*.** Flags, RPATH wiring, permission recipes and local quirks are
what it uniquely knows — copy those. The module list is a snapshot of what the *previous*
version needed, and it silently rots: dependencies gain new requirements, and the
versions it names fall behind what is published. A case study that inherited the previous
version's list built cleanly while linking one dependency several major versions stale
and falling back to an OS library in place of the module a newer release had introduced.
Derive the dependency set from upstream and re-resolve every version —
`upstream-recipes.md`, and Step 3 of the skill.

Related packages are worth reading even when the name differs — `dirac/24`'s notes state
outright that its Boost recipe was "swiped from the boost/1.83.0 notes.txt".

## Find by install style

Current counts, so you can tell whether a recipe still matches:

```bash
cd /share/pkg.8

# Singularity — MUST exclude the boilerplate; see the trap below
grep -lIiE 'singularity (build|pull|exec|run|shell)|scc-singularity' */*/notes.txt

grep -lIi  'conda create'   */*/notes.txt
grep -lIi  'pip install'    */*/notes.txt
grep -lIiE 'python3? -m venv|virtualenv ' */*/notes.txt
grep -lIi  'cmake'          */*/notes.txt
grep -lIiE 'configure --prefix' */*/notes.txt
grep -lIiE 'module load cuda|--nv ' */*/notes.txt
grep -lIiE 'third-party|third_party' */*/notes.txt
grep -lIi  'R CMD INSTALL'  */*/notes.txt
```

### ⚠️ The Singularity boilerplate trap

`template_notes.txt` emits this unconditionally, so most generated files carry it (342 of
546 — installers delete it from the rest):

```
# If this is Singularity container install see:
# https://github.com/bu-rcs/software_installation/wiki/Installing-a-module-inside-of-a-Singularity-container
```

So `grep -lIi singularity */*/notes.txt` returns **364** files while only **46** contain
an actual command. Match on a verb (`singularity build|pull|exec|run|shell`) or on
`scc-singularity`. The same caution applies to any pattern that might appear in template
text rather than installer-written text.

## Find by dependency

The way to find a working precedent for a hard dependency:

```bash
cd /share/pkg.8
grep -lI  'module load openmpi'        */*/notes.txt
grep -lIi 'module load gcc/12.2.0'     */*/notes.txt
grep -lI  'SCC_NETCDF'                 */*/notes.txt   # who consumes a package's vars
grep -nI  'module load'                <pkg>/<ver>/notes.txt   # one package's prereqs
```

To see which modulefiles declare a prereq:

```bash
grep -lI 'prereq("openmpi' /share/module.8/*/*/*.lua
```

## Find by installer or date

```bash
cd /share/pkg.8
grep -hI '^INSTALLER:' */*/notes.txt | awk '{print $2}' | sort | uniq -c | sort -rn
grep -lI 'INSTALLER:   bgregor' */*/notes.txt

# installs by year
grep -hI '^INSTALLED:' */*/notes.txt | grep -oE '[0-9]{2}$' | sort | uniq -c

# only 2025/2026 installs — the most current conventions
grep -lIE '^INSTALLED: +[0-9]{2}/[0-9]{2}/2[56]' */*/notes.txt
```

By volume: `bgregor` 132, `yshen16` 106, `milechin` 77, `mhorn` 63, `aramp10` 41,
`kkurkela` 22, then a long tail. Files span 2023–2026 (2023→149, 2024→170, 2025→148,
2026→79), so style and conventions drift across the corpus — **prefer recent
precedents**.

## Find modulefile precedents

Same technique against the generated modulefiles:

```bash
cd /share/pkg.8
grep -lI 'CONDA_ENVS_PATH'   */*/modulefile.lua      # how conda envs are exposed
grep -lI 'SCC_.*_LICENSE'    */*/modulefile.lua      # how license paths are set
grep -lI 'family('           */*/modulefile.lua
grep -lI 'LD_LIBRARY_PATH'   */*/modulefile.lua

# or against the live symlinks, which shows the category too
grep -lI 'CONDA_ENVS_PATH' /share/module.8/*/*/*.lua
```

And to read one directly: `module show <pkg>/<version>`.

## How to read what you find

`notes.txt` is an engineering transcript, not a specification. A given file may contain:

- **Failed attempts left in place** alongside the approach that worked — sometimes two
  full recipes (a GPU build and a CPU build) where only one shipped.
- **Accepted test failures**, recorded with reasoning ("21 tests failed, many were
  timeouts, I think this is ok").
- **Expired signed download URLs** with embedded `Expires=`/`Signature=` query strings
  that will not fetch anything today.
- **Host- and date-specific details** — a note saying "built on scc-i02 with 64 cores"
  describes one run, not a rule.
- **Interactive/manual steps** (editing a file in `ccmake`, clicking through a GUI test)
  that are not reproducible by script.

Treat a single note as one installer's experience on one date. Corroborate across
several — ideally recent ones — before treating anything in it as the way things are
done. Where several disagree, the more recent and the more frequently repeated is the
better guide.

### Weight published installs above unpublished ones

Before trusting a prior `notes.txt`, check whether that version was ever **published**
as a module. A published install was finished, tested and promoted — someone signed off
on it. An unpublished tree has no such warrant: it may be mid-install, abandoned after
the approach failed, retired, or an internal variant. **95 of 559 versioned `pkg.8`
directories are unpublished** (~18%, measured 2026-08) — see
[lmod.md](../../../references/lmod.md).

This matters more for prior art than for dependencies. A missing dependency module
fails loudly at build time; a recipe copied out of an abandoned install fails silently,
because it looks exactly like a working one. The half-finished attempt and the shipped
recipe are both just `notes.txt`.

```bash
# Which versions of <pkg> are actually published?
module avail <pkg>

# Same question from the filesystem, when you want the mapping side by side.
# `find -ipath` because the pkg.8 directory and the modulefile need not agree on
# case: /share/pkg.8/r/4.5.2 is published as R/4.5.2. A case-sensitive comparison
# reports published packages as unpublished -- verified, it mislabels all four R
# versions. (`shopt -s nocaseglob` does NOT fix this: quoted path components are
# not case-folded.)
pkg=<pkg>
for v in /share/pkg.8/$pkg/*/; do
  ver=$(basename "$v")
  if find /share/module.8 -maxdepth 3 -ipath "*/$pkg/$ver.lua" -print -quit 2>/dev/null | grep -q .
    then s=published; else s=UNPUBLISHED; fi
  printf '%-24s %s\n' "$pkg/$ver" "$s"
done
```

`module avail <pkg>` is the reliable form and needs no such care — Lmod matches
case-insensitively on the search term. Reach for the loop only when you want the
whole mapping at once.

Practical ordering when several prior versions exist: **published and recent** beats
published and old, which beats unpublished. Read an unpublished note if it is all you
have — the failed attempts in it are often the most informative part — but corroborate
anything you take from it against a published install before adopting it, and say in
your own `notes.txt` where the recipe came from.

**Published does not mean built on this OS.** These are independent properties and
`module avail` shows neither. 843 of the published modulefiles under `/share/module.8`
resolve into `/share/pkg.7` (CentOS 7) against 529 into `/share/pkg.8` (Alma 8), plus 18
into `/share/pkg` (CentOS 6) — so **most published modules are CentOS 7 builds**, and a
prior version that passes the "is it published?" test may still be a cross-generation
recipe. Check which tree it lives in before treating its `notes.txt` as current
practice:

```bash
readlink -f /share/module.8/<category>/<pkg>/<version>.lua    # pkg.8 / pkg.7 / pkg
```

A `pkg.7` note is still worth reading — often it is the only prior art for that package
— but it was written against different compilers, system libraries and available
modules. Take its structure and its warnings; re-derive its versions. Counts and the
generation map: [scc-environment.md](../../../references/scc-environment.md).

Two caveats, so this is not applied too mechanically:

- **Absence of a symlink is not proof of failure.** A version can be unpublished for
  reasons unrelated to quality — a build input, a per-user request, a variant kept
  deliberately off `MODULEPATH`.
- **The newest version of a package is often unpublished simply because it is still
  being installed.** Check the dates before reading anything into it.

## Ask the tool

| Question | Command |
|---|---|
| What does this module provide? | `module show <pkg>/<version>`, `module help <pkg>/<version>` |
| Which versions exist? | `module avail <pkg>`, `ls /share/pkg.8/<pkg>/` |
| Search by keyword | `module keyword <term>` |
| Is a private wiki readable? | `module load gh; gh auth status` |

This file documents what those don't say: how to search 500+ `notes.txt` files without
timing out, the boilerplate false-positive trap, and how to read an engineering transcript.

## Verify these recipes

Run each of the counted commands above and compare against the stated counts. If a count
has drifted noticeably, packages have been added since this file was written — the recipe
is still correct, only the number is stale.

```bash
ls /share/pkg.8/*/*/notes.txt      | wc -l
ls /share/pkg.8/*/*/modulefile.lua | wc -l
time grep -lIi 'cmake' /share/pkg.8/*/*/notes.txt | wc -l   # ~1s, 109
```

## Reading the private RCS wiki

RCS's own installation guide lives in a **private** GitHub wiki. Anonymous fetches of
`github.com/bu-rcs/software_installation` return 404. It is readable with the `gh` module
and BU credentials:

```bash
module load gh                 # from /share/module.8/utilities
gh auth status                 # confirm a logged-in account first

# read the wiki (16 pages of RCS install procedure)
git clone https://github.com/bu-rcs/software_installation.wiki.git

# or query the repo/wiki without cloning
gh repo view bu-rcs/software_installation
gh api repos/bu-rcs/software_installation/git/trees/master?recursive=1 --jq '.tree[].path'
```

Verified visibility (via `gh repo view --json visibility`):

| Repo | Visibility | Contains |
|---|---|---|
| `bu-rcs/software_installation` (+ wiki) | **private** | The install procedure, 16 wiki pages |
| `bu-rcs/SCC-Job-Troubleshooting` (+ wiki) | **private** | Job/queue/memory/GPU troubleshooting, 20 wiki pages |
| `bu-rcs/newpkg` | **private** | The scaffolding tool |
| `bu-rcs/rcs_tools` | **private** | Software-catalogue generation |
| `bu-rcs/PkgAutoTest` | public | The test harness |

Clone any wiki by appending `.wiki.git`:

```bash
git clone https://github.com/bu-rcs/SCC-Job-Troubleshooting.wiki.git
```

**If `gh auth status` shows no account, stop and ask the user** rather than guessing at
the wiki's contents — do not attempt to authenticate on their behalf. Wiki pages worth
knowing about:

| Page | Covers |
|---|---|
| `Home` | Quick navigation and the module install decision tree |
| `Basics:-How-to-Install-a-Software-Module-(Basics)` | The end-to-end install procedure |
| `Basics:-Handling-the-Installation-Request` | Ticket/request handling |
| `Writing-Software-Tests`, `Module-Testing---Alma8` | `test.qsub` rules and examples |
| `Installing-a-module-inside-of-a-Singularity-container` | The full container procedure  |
| `Python-Software` | conda/venv modules, wrappers, multi-version Python libraries |
| `Building-Software-With-CMake`, `Building-Software-With-Gnu-"configure"` | Build case studies |
| `Lua-Module-Tricks` | Site-custom Lmod functions |
| `Module-Installs-Into-Project-Spaces` | Private module trees under `/projectnb` |
| `Installing-a-module-using-Spack` | Spack-based installs |
| `Perl`, `Installing-Matlab-based-software`, `Specialty-Pages` | Language- and package-specific notes |
| `Software-Availability-Web-Page` | How the public software catalogue is generated |

And in the **`SCC-Job-Troubleshooting`** wiki, when a build or test misbehaves:

| Page | Covers |
|---|---|
| `Process-Reaper` | Exact thresholds, `pr1.x`, reaper emails |
| `Out-of-Memory` | Why `maxvmem` misleads; `ru_maxrss` vs `mem`; confirming an OOM kill |
| `Common-Job-Errors` | Exit codes, `Eqw`, CRLF endings, quota failures |
| `Queues-and-Nodes` | "no suitable queues", `qselect`, `qconf`, queue limits |
| `GPU-Issues` | Idle-GPU reaper, exclusive-process mode, MPS, NCCL settings |
| `MPI-Issues` | Batch-system launching, `xthi`, hybrid placement flags |
| `CPU-Issues`, `Module-Issues` | `detect_simd()` usage, version pinning, `--ignore-cache` |
| `I-̸-O-and-the-Fileserver`, `Network-and-File-Transfer` | Filesystem and transfer problems |

## Worked examples named by the RCS wiki

Useful precedents cited by the wiki rather than found by grep. **Verified locations** — most
predate the Alma8 migration and live under `/share/pkg.7`, so read them for technique, not
for current paths:

| Package | Lives in | Illustrates |
|---|---|---|
| `bader/1.05` | `pkg.8` | A test comparing against reference outputs, running in `$TMPDIR` |
| `ccache/4.6.1` | `pkg.8` | A Spack-based install |
| `fenicsx`, `humann` | `pkg.8` + `pkg.7` | Docker → Singularity conversions |
| `glfw/3.3.7` | `pkg.7` | A straightforward CMake build, including the `lib64` case |
| `epic2/0.0.52` | `pkg.7` | conda env hidden behind a wrapper script |
| `cget/0.2.0` | `pkg.7` | virtualenv behind a wrapper script |
| `qiime2/2021.8` | `pkg.7` | conda env the user activates, with an `LmodMessage` |
| `pytorch/1.13.1` | `pkg.7` | Libraries built for several Python versions |
| `conn/21.a` | `pkg.7` | MATLAB toolbox via `MATLABPATH` |

Search `/share/pkg.8/*/*/notes.txt` for a current-generation equivalent before copying a
`pkg.7` recipe verbatim.

## Further reading

| Source | Covers |
|---|---|
| <http://sccsvc.bu.edu/software/#/> | The public catalogue of installed SCC software — regenerated daily at 4am from Lmod's `spider` |
| <https://www.bu.edu/tech/support/research/software-and-programming/software-and-applications/> | BU's software pages |
| <https://github.com/bu-rcs/rcs_tools> | `generate_rcs_json.py`, which builds the catalogue JSON. ⚠️ **private** |
| <https://github.com/bu-rcs/software_installation/wiki> | The RCS wiki. ⚠️ **private** — see the `gh` recipe above |

`module show <pkg>/<version>` and the package's `help` block are also worth reading — they
record what the installer intended users to see.
