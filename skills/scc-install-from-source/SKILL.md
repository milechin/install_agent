---
name: scc-install-from-source
description: >
  Install software on the BU Shared Computing Cluster (SCC) into /share/pkg.8 as
  an Lmod module, following RCS staff conventions: scaffold the package with the
  `newpkg` tool, resolve module prerequisites, build or unpack inside an
  interactive job, fill in the generated modulefile.lua and notes.txt, set
  permissions, test via the module.8/test tree, and promote to production. Covers
  every install shape used on the SCC — compiling from source, prebuilt binary
  tarballs, Singularity containers, and language-runtime installs (pip, venv,
  conda, R, MATLAB) — since a plain compile is a minority of installs. Use when
  asked to install/build/compile/package software on the SCC, add a new version
  of an existing /share/pkg.8 package, or write an SCC modulefile. Assumes Claude
  is already running inside an interactive job on a compute node.
---

# SCC software install (RCS staff)

Playbook for installing software on the BU SCC into `/share/pkg.8`, exposed to
users via Lmod modulefiles. Audience: RCS staff.

The skill is named "from source" for historical reasons, but it covers **every
install shape**: compiling, prebuilt tarballs, containers, and language-runtime
installs. Step 5 picks the shape — see `references/install-styles.md` for how
common each one actually is.

## Operating rules (REQUIRED — do not skip)

1. **Approve every step.** Work one step at a time. Before executing any step,
   present a concise **proposed plan** — the exact commands you will run and the
   files you will create/change — and **wait for the user to approve or amend**.
   Do not run a step's commands until approved. After executing, report results,
   then propose the next step. Never run the whole workflow autonomously.

   **Every proposed plan must open with a `References:` line.** Consult the
   index in *Bundled references* below and state, for this step:

   ```
   References: <file> — <the specific thing you are taking from it>
               <file> — <...>
               (or: none — <why no reference applies to this step>)
   ```

   Name a file **only if you actually read it in this session**; if you have not,
   read it first or do not list it. Listing a file you did not open is worse than
   listing nothing, because it makes an unchecked step look checked.

   **If this step is a retry of a step that already failed, the plan must also open
   with:**

   ```
   Retry <n> of <component> — first error: <the verbatim first error line>
     Same as previous attempt? yes / no
     Changed: <the one thing you changed>
     Why that should fix it: <one sentence>
   ```

   This lives here, in the rule that applies to every step, for the same reason the
   `References:` line does: as step-5 advice it was read, quotable, and not used. A
   measured run made two build attempts with the rule verbatim in context and wrote
   zero declarations. A retry is a step, so it carries the step format.

   This exists because the index alone does not work. Measured across test runs:
   when the reference matching the install shape was read, its rule was followed;
   when it was not read, the same rule was missed — while the index sat in
   context, correctly describing the file, the whole time. Deciding *per step*
   is the part that was missing.

2. **Write scope.** The **only** directory you may write to during the install is
   the package directory `newpkg` creates: `/share/pkg.8/<pkg>/<version>/`. **Any
   write or update outside that directory requires explicit user approval**,
   called out by exact path. This includes:
   - running `newpkg` itself (it creates the dir under `/share/pkg.8`),
   - the modulefile symlinks under `/share/module.8/test/...` and
     `/share/module.8/...`,
   - anything else elsewhere on the cluster.

3. **No privileged installs.** There is **no `sudo`/root**, and **OS package
   managers do not work** (`dnf`, `yum`, `apt`, `rpm -i`, …). Never propose them.
   Satisfy every dependency by either (a) `module load`-ing an existing SCC
   module, or (b) building it from source into the package dir. Language-level
   user installs that need no root (e.g. `python -m venv` + `pip install` into a
   venv under `install/`) are fine.

4. **Deletes always need approval.** Any directory deletion — even inside the
   package dir — is proposed as its **own step naming the exact path**, and run
   only after explicit approval. Cleanup is limited to wiping `build/` (common
   for a clean rebuild) and deleting the contents of `install/`. **Never** delete
   `DIST/` (pristine downloads) or `src/`. The `scc-build` agent never deletes on
   its own; if a clean rebuild is needed it recommends the cleanup for you to get
   approved.

5. **Never leave this node without approval.** Do not `ssh`, `rsh`, or otherwise
   run commands on another host — not `scc-i01`/`scc-i02`, not a login node, not
   a compute node — unless the user has approved that exact hop as its own step.

   This is a separate rule from write scope because **hopping hosts discards
   every constraint the current session operates under**: the job's core
   allocation and `$NSLOTS`, the `$TMPDIR` you were given, and — during a
   sandboxed practice run — the sandbox itself. A command that is safely
   contained here is unconstrained on the other side of an `ssh`. The right move
   is to stop and tell the user what needs to run elsewhere, and let them start a
   session there.

6. **Every external download needs its source approved, not just the command.**
   Before fetching anything from the network — a source tarball, a `git clone`, a
   `docker://` image, a conda channel, a `pip` package — state **the exact URL or
   image reference and where you got it from**, and wait for approval of *that*,
   not merely of a `wget` line.

   You are placing code from the internet into a directory that becomes a module
   loaded by the whole university. A plausible-looking URL is the cheapest attack
   surface here, and a typosquatted domain, an abandoned mirror, or a package with
   a one-character-off name all look completely ordinary inside a build recipe.

   Say which of these the URL is, in these words:
   - **upstream official** — the project's own site, release page or VCS tags
   - **prior art** — taken from an earlier version's `notes.txt` (say which file)
   - **registry** — a container/language registry, naming the exact namespace
   - **upstream recipe** — a URL, tag or checksum read out of a Spack, conda-forge
     or bioconda recipe (say which). Third-party metadata, not the project's own
     release page — confirm it against upstream before treating it as official
   - **search result / inferred** — you constructed or found it. **Say so
     explicitly.** This is the case that most needs a human eye, and the one
     easiest to present as though it were official.

   Never quietly substitute a mirror, a rewritten URL, or a "newer" release than
   the one requested. If the obvious URL 404s, report that and propose
   alternatives with their provenance — do not go looking for any host that
   still serves the file.

All six rules apply to every step below — the per-step plan must flag any
out-of-scope path it touches, contain no privileged commands, surface any
delete as its own approval-gated step, never silently change host, name the
provenance of anything downloaded, and — when the step is a retry — state the
first error, whether it changed, and what you altered.

## Practice / sandbox mode

For practice or dry runs, install into a **disposable sandbox** instead of the
real shared trees, so nothing in `/share` is touched.

First, establish the sandbox root. **Ask the user where it should live, or
propose one** (a directory they own — e.g. a scratch dir like
`$TMPDIR/scc-sandbox`, or a project-space dir under `/projectnb/<project>/`).
Once they approve, create the mirror layout under it:

```bash
SANDBOX=<path the user chose>          # e.g. /projectnb/<project>/scc-sandbox
mkdir -p "$SANDBOX/pkg.8" "$SANDBOX/module.8/test"
```

When in practice mode, **substitute these roots everywhere below**:

| Production | Practice (sandbox) |
|-----------|--------------------|
| `/share/pkg.8` | `$SANDBOX/pkg.8` |
| `/share/module.8/test` | `$SANDBOX/module.8/test` |
| `/share/module.8` (promotion) | `$SANDBOX/module.8` |

Notes for practice mode:
- Run `newpkg` from `$SANDBOX/pkg.8`. It will warn *"We are not in
  /share/pkg.8. Continue?"* — answer `y`. The generated `notes.txt` /
  `modulefile.lua` bake in this sandbox `$PWD`, so the install is self-contained.
  The mechanism behind that warning: `references/newpkg.md`.
- `newpkg` still *reads* prior metadata from the real `/share/pkg.8/<pkg>`
  (category/desc/url/keywords) read-only — that's expected and harmless.
- The write-scope rule still applies, scoped to the sandbox package dir; the
  sandbox `module.8` symlinks are the only "out-of-scope" writes and are safe to
  approve since they live in the sandbox.
- A conda or venv environment built in the sandbox **cannot be promoted**: its
  shebangs hardcode the sandbox path (`${CLAUDE_PLUGIN_ROOT}/references/language-ecosystems.md`). A
  practice run of such an install validates the procedure, not the artifact.
- Default is **production** (`/share/...`). Only use sandbox roots when the user
  asks for a practice/dry run.

## Reference first

The best reference for "how we do it" is a completed install of the same or a
related package. **Read a prior `notes.txt` first** — it is both the recipe and
the historical record. Canonical worked example: `/share/pkg.8/palm/25.10/`
(`notes.txt` = recipe, `modulefile.lua` = env-var/prereq conventions).

**Prefer prior versions that were actually published.** Run `module avail <pkg>`
and weight those versions first: a published install was finished and promoted,
while an unpublished tree may be mid-install, abandoned, retired, or internal —
a substantial minority of them are. A recipe copied out of an abandoned
install fails *silently* — it looks identical to a working one. If an
unpublished note is all you have, use it, but corroborate before adopting it and
record the source in your own `notes.txt`. Recipes:
`references/finding-prior-installs.md`.

### Bundled references (read on demand)

References live in two places, and the split matters:

- **`${CLAUDE_PLUGIN_ROOT}/references/`** — **general SCC facts**, true regardless of what you are
  doing. Each ends with a `## When installing software` section holding the
  install-specific implications, so the body stays task-neutral.
- **`${CLAUDE_SKILL_DIR}/references/`** — the **install process
  itself**: the tooling, the artifacts it produces, and RCS practice.

Every file closes with the commands that re-verify its claims. `rcs-conventions.md`
holds staff practice, labeled as such.

**Path convention below:** a bare `references/X.md` means this skill's own
directory; `${CLAUDE_PLUGIN_ROOT}/references/X.md` means the shared general set.

**Resolved locations for this session:** plugin root `${CLAUDE_PLUGIN_ROOT}`; this skill's
directory `${CLAUDE_SKILL_DIR}`. The reference files cannot expand those variables, so where
they write `<plugin-root>` or `<skill-dir>` they mean these two paths.

**General SCC facts** — `${CLAUDE_PLUGIN_ROOT}/references/`

| File | Read it when |
|------|--------------|
| `wiki.md` | **Read first.** How to read the RCS installation wiki and find a page through the generated wiki index. Many procedures now live there only. |
| `scc-environment.md` | Orienting: OS, `distro` mapping, `$TMPDIR`, quotas, package-directory permissions, login vs compute nodes. |
| `lmod.md` | Site Lmod functions (internals), module-load logging, compiler families, **and what to do when `module` is missing from a shell** (source `lmod.sh`, never `modules.sh`). The module tree, categories and `SCC_<PKG>_*` are on the wiki. |
| `sge-job-settings.md` | Reading a job and requesting resources: `NSLOTS`, `PE`, `h_rt`, `qstat`, `qconf`. |
| `job-failures.md` | **The job died.** Reaper thresholds, exit 137, OOM vs reaper, `Eqw`, `qacct` memory fields, quotas. |
| `build-failures.md` | **The compile or link failed — or linked the wrong thing.** The troubleshooting procedure is on the wiki's CMake and configure pages; this holds the worked `gmplib` case. Undefined symbols, missing headers, version floors *and* ceilings, `lib` vs `lib64`, verifying linkage with `readelf`/`ldd`. |
| `gpu-and-cuda.md` | GPUs are involved — hardware, compute capabilities, `$CUDA_VISIBLE_DEVICES`, exclusive-process mode. |
| `mpi-and-openmp.md` | MPI or OpenMP — compiler/MPI pairing, PEs, placement, `xthi`. |
| `containers-singularity.md` | Containers — what `scc-singularity` does, the image cache, the sandbox workflow. The install procedure is on the wiki. |
| `language-ecosystems.md` | Python — pip prefixes, venv/conda traps. R, Perl, MATLAB and wrapper scripts are on the wiki. |

**The install process** — `${CLAUDE_SKILL_DIR}/references/`

| File | Read it when |
|------|--------------|
| `finding-prior-installs.md` | **Before step 1, always.** How to search the prior installs, and how to read RCS's other private repos with `gh`. |
| `upstream-recipes.md` | **Step 3, whenever the dependency set is not obvious.** Deriving dependencies from Spack / conda-forge / bioconda recipes, and what those recipes cannot tell you. |
| `newpkg.md` | Scaffolding: prompts, keyword rewriting, exactly what gets created. |
| `module-install-from-yaml.md` | **Step 1, when a `module_input.yaml` is provided.** Which yaml field feeds which step of this skill. A mapping only — it does not replace the steps or their approvals. |
| `install-styles.md` | Deciding *how* to install — shapes and how common each is, prebuilt binaries, `third-party` sub-prefixes, parallel builds. Autotools and CMake are on the wiki. |
| `notes-and-modulefile-template.md` | Filling in `notes.txt` / `modulefile.lua` — every template field and its source. |
| `testing-and-promotion.md` | PkgAutoTest internals, the report columns, `module_check` behaviour. The `test.qsub` rules and promotion steps are on the wiki. |
| `rcs-conventions.md` | **Convention, not fact.** Arch flags, licenses, permissions, how to write notes, container packaging. |

The operating rules above always win over anything in `references/`.

RCS's own installation wiki (`bu-rcs/software_installation`) is the authority for the
procedures, and several references now point to it instead of repeating it. It is a
**private** repo, read from a local clone (`${CLAUDE_PLUGIN_ROOT}/references/wiki.md`).

## Hard preconditions (check before proposing step 1)

0. **The wiki clone must exist, and its index must be current.** Run
   `${CLAUDE_PLUGIN_ROOT}/scripts/wiki-sync.sh info`. If it reports no clone, **stop** and tell the user: the
   references send you to the wiki for procedures they no longer carry. If the clone is
   old, say how old and let the user decide whether to refresh it
   (`${CLAUDE_PLUGIN_ROOT}/scripts/wiki-sync.sh update --as-me`, run by them). If
   `${CLAUDE_PLUGIN_ROOT}/scripts/wiki-sync.sh index --check` exits 1, run `${CLAUDE_PLUGIN_ROOT}/scripts/wiki-sync.sh index`
   (it only reads the clone and writes the index inside it; if that fails because the clone is read-only,
   tell the user to rebuild it on the host). Then read the wiki index (the path on the `index:` line
   of `info`) and open the wiki pages that match the install.
1. **Must be on a compute node, not a login node.** Builds never run on login
   nodes. Verify the interactive job:
   ```bash
   echo "host=$(hostname)  NSLOTS=${NSLOTS:-UNSET}"
   ```
   If `NSLOTS` is unset or the host is a login node (`scc1`, `scc2`, `scc4`,
   `scc-ondemand*`, `geo`, etc.), **stop** and tell the user to start an
   interactive job (`qrsh`) and launch Claude inside it. The user sets this up.
   Why `NSLOTS` is the test, and the rest of the job environment:
   `${CLAUDE_PLUGIN_ROOT}/references/sge-job-settings.md`.
2. `NSLOTS` is the core count for every parallel build — use `make -j$NSLOTS`,
   `%make_options -j $NSLOTS`, etc. Never hardcode a job count. This is
   **enforced**: a compute-node reaper terminates jobs that use more processors
   than they were allocated, so overshooting loses the build. Login nodes kill
   any process past 15 minutes of CPU time. Exact thresholds:
   `${CLAUDE_PLUGIN_ROOT}/references/job-failures.md`.
3. **Check the wall clock before a long build.** The `qrsh`/`qsub` default is
   **12 hours** (`-l h_rt=hh:mm:ss` to override) and builds in the corpus run
   for hours. If the job may not have enough time left, say so and let the user
   restart with a longer limit rather than losing the build mid-compile.
4. **Declare the install shape, and the references it implies.** Before step 1,
   say which of these the package is and which references you will therefore
   read — then read them:

   | Shape | Read |
   |---|---|
   | Compiled from source | `references/install-styles.md` |
   | Prebuilt binary tarball | `references/install-styles.md` |
   | Container (`.sif`) | `${CLAUDE_PLUGIN_ROOT}/references/containers-singularity.md` |
   | Python / R / Perl / MATLAB | `${CLAUDE_PLUGIN_ROOT}/references/language-ecosystems.md` |
   | Uses MPI or OpenMP | `${CLAUDE_PLUGIN_ROOT}/references/mpi-and-openmp.md` |
   | Uses a GPU | `${CLAUDE_PLUGIN_ROOT}/references/gpu-and-cuda.md` |

   Shapes combine — a conda package inside a container is both. Prior art often
   settles this: if the previous version's `notes.txt` runs `conda create`, the
   shape is a language runtime whatever else it does.

   State it plainly, e.g. *"Shape: conda environment + wrapper script → reading
   `language-ecosystems.md`."* A wrong guess corrected at this point costs
   nothing; an unexamined one propagates through every later step.

## Step 1 — Research (read-only)

> Search recipes: `references/finding-prior-installs.md`. Bound every corpus
> grep to `/share/pkg.8/*/*/notes.txt` — a bare `grep -r /share/pkg.8` takes
> over two minutes.

- List existing installs: `ls /share/pkg.8/<pkg>/`, then read the most recent
  `notes.txt`. Reuse its prerequisites, compiler choice, and quirks.
- No prior version? Find packages that solved the same problem — same build
  system, same dependency, same install style.
- Find the upstream source URL and the target version's tarball.
- **Read the upstream build documentation before proposing anything** — the
  project's build/install page, or `INSTALL` / `BUILD.md` in the source tree. Pull
  out: required and optional dependencies with minimum versions; the build system
  and its minimum version; the exact tarball name and extension (`.tar.gz` /
  `.tar.xz` / `.tar.bz2` / `.zip`); build-time-only tools; glibc or platform
  requirements; the license file; and any shipped example inputs worth reusing as
  tests. Doing this first surfaces a missing dependency or a wrong tarball URL
  before a build fails on it. Summarize what you found in the proposal.
- **Confirm the requested version exists before going further.** A version in a request
  is someone's paraphrase, not a fact. Reconcile it against upstream — tags and releases
  are different things, so a version can be tagged with no release page — and against the
  channel you would install from (PyPI, conda-forge/bioconda, CRAN may not carry what
  upstream does, in either direction). Per GitHub's REST API docs, `/releases/latest` is
  the most recent non-prerelease by *creation date*, which is not necessarily the highest
  version: read the full `/releases` and `/tags` lists. If the version is a pre-release or
  is missing from the place you would install it from, stop and take it back to the user
  before proposing anything.
- **Compiler choice:** follow what the prior `notes.txt` / upstream docs specify.
  If unspecified, default to the **system gcc**. Discover toolchains and
  dependency modules with `module avail <name>` / `module spider <name>`.
- *Propose:* the package, version, source URL, prerequisites, and compiler you
  intend to use → get approval before scaffolding.

## Step 2 — Scaffold with `newpkg` (do NOT hand-create the layout)

> Out-of-scope write: `newpkg` creates the package directory under
> `/share/pkg.8`. Propose the exact answers and get approval before running it.
> Full tool behavior: `references/newpkg.md`.

`newpkg` creates the directory structure (`DIST build install src test`) and
pre-populates `notes.txt` and `modulefile.lua` from templates, auto-filling
Category / Description / URL / Keywords from the latest prior install. It is the
canonical scaffolding tool (source: github.com/bu-rcs/newpkg).

**It must be run from `/share/pkg.8`** — the generated paths bake in `$PWD`.

```bash
cd /share/pkg.8
module load newpkg
newpkg
```

It prompts, in order, for: **name, version, category, short description,
prereqs, URL, keywords**. `references/newpkg.md` documents each field, the valid
category list, and the keyword rewriting — read it before proposing answers
rather than reproducing the list here.

`newpkg` is **interactive** (`read` prompts). Preferred: let the user run it, or
run it yourself and answer each prompt. Only feed it non-interactively
(`printf '%s\n' name ver cat desc prereqs url keywords | newpkg`) when every
value is valid — invalid category/version re-prompt, and piped values overwrite
the pre-filled desc/url/keywords.

For repeated or scripted installs, the `module_input.yaml` + `run_newpkg.sh`
pattern (documented in `references/newpkg.md` — *Scripted non-interactive newpkg*
section) is more robust: it validates inputs before feeding them and avoids
prompt-misalignment on re-prompts. Always pass the yaml file as an absolute
path — the script `cd`s to the package root before parsing. In practice mode set
`PKG_ROOT=$SANDBOX/pkg.8` so it runs there (it then answers `newpkg`'s
"not in /share/pkg.8" prompt itself).

**When a filled-in `module_input.yaml` is provided, read
`references/module-install-from-yaml.md` at step 1.** It maps each yaml field to the
step that uses it, so you can propose each step from the yaml's values. It is a
mapping, not a procedure: the steps below, their approval gates, the write scope, the
delete rule and the `scc-build` hand-off all still apply, and the yaml's values —
`source_url` especially — are unverified until you have checked them.

The resulting `/share/pkg.8/<pkg>/<version>/` — `DIST/` `src/` `build/`
`install/` `test/` plus `notes.txt` and `modulefile.lua` — is **your writable
scope**. What each directory is for: `references/newpkg.md` and the wiki's basic install page
(the wiki index; see `wiki.md`).

Create `install/scripts/` (inside the package dir) if the package ships a
user-side setup script.

## Step 3 — Resolve prerequisites

> Toolchain inventory, compiler-suffixed MPI naming, and the load-order gotcha
> (some modules set `CC`/`CXX`): `${CLAUDE_PLUGIN_ROOT}/references/lmod.md`.

`module load` the dependency modules the build needs (compiler, MPI, math/IO
libs) and record the exact `module load` lines in the `Prerequisites` section of
`notes.txt`. Prefer SCC modules over system libraries for reproducibility. If a
dependency has no module, build it from source into the package dir (no `sudo`,
no OS package manager — see operating rule 3).

**Derive the dependency set; do not inherit it. In this order:**

1. **Upstream first** — the target version's own `INSTALL`/`README`/`CMakeLists.txt`,
   cross-checked against the Spack, conda-forge or bioconda recipe:
   `references/upstream-recipes.md`.
2. **Read the changelog, bounded** — from the target version's entry down to the
   version already installed on the SCC, stopping there; or the last three releases
   if nothing is installed. Report what it says about new or changed dependencies,
   minimum-version bumps, build options, and anything that belongs in `notes.txt`
   (soname bumps, new binaries, removed drivers). Proposing a new build option needs
   a reason and approval — "the changelog mentions it" is not one.
3. **Resolve each one to a module** with `module avail` / `module spider`, as below.
4. **Then compare against prior art** — and treat every difference as a question to
   answer, not a discrepancy to smooth over. For each module the previous version
   loaded, state whether a newer one is published and whether this version needs it;
   for each dependency upstream names that prior art lacks, say where it came from.
   **Report the deltas in the step plan.**

This ordering is not bureaucratic. A case study that inherited its module list from the
previous version built cleanly — every binary present, smoke test passing, the same
feature list as production — while linking one dependency several major versions stale
and falling back to an OS library because a newly-added dependency was never noticed.
**Missing dependencies mostly do not fail the build.** They subtract capability, or bind
the install to an unmanaged system library, and nothing before Step 8 will tell you.

**Every dependency must resolve through the module system — verify, don't assume.**

```bash
module avail <dep>              # what versions are actually published?
module load <dep>/<version>     # must succeed, for the exact version you will use
```

- **A directory under `/share/pkg.8` is not a module**, and `/share/module.8/test`
  does not count either. A sizeable share of installed version dirs have no
  published modulefile, and one staged only under `test` is off the default
  `MODULEPATH`. Either way the dependency is unavailable to users, which surfaces
  as a broken module for them rather than a build failure for you.
- **Never substitute a `/share/pkg.8/...` path for an unavailable module** — do not
  point `-I`, `-L`, `LD_LIBRARY_PATH`, or a `-DXXX_ROOT=` at another package's
  install tree because its module will not load.
- If the version you need is unpublished, the choices are: use a published version,
  build the dependency from source into your own package dir, or ask the owner to
  publish it. Record which you chose in `notes.txt`.

**Verifying a dependency with `module load` is not the same as building with it
loaded.** Most installs do build with the modules loaded — it is the majority
practice — but `LD_LIBRARY_PATH` affects every program the build runs, including
`awk`, `sed` and `make`. A module that ships a library the toolchain itself uses will
shadow the system copy, and the result can be a build that hangs with no error at all.
A measured case: `gmplib/6.3.0` on the build's `LD_LIBRARY_PATH` makes an autoconf
`configure` spin forever, because `gawk` links `libgmp`.

**The fix is the mechanism, not the version.** Use the dependency by explicit path
(`-I`, `-L`, `PKG_CONFIG_PATH`, `--with-<x>-prefix=`) and keep it off the build's
`LD_LIBRARY_PATH`; the module still belongs in `prereq` and on the *runtime* path.
Do **not** go looking for another version of the dependency that makes the symptom
go away — one that "works" may be a `pkg.7` CentOS 7 build, and swapping to it trades
a visible hang for an invisible cross-OS dependency. Check with
`readlink -f /share/module.8/*/<dep>/<ver>.lua` before believing a version swap fixed
anything. Mechanism, reproduction and the worked comparison:
`${CLAUDE_PLUGIN_ROOT}/references/build-failures.md`.

**Read the wiki's page on the module tree for this step** (find it through
the wiki index, see `wiki.md`) — which tree a module comes from and why an install
directory is not evidence that a module is published. The page states no counts, so
there is nothing here to drift.

## Step 4 — Download & unpack (writes inside the package dir)

> Which shape applies — unpack to `src/`, unpack straight into `install/`, a
> prebuilt tarball, a container pull, or a language-runtime install:
> `references/install-styles.md` and `${CLAUDE_PLUGIN_ROOT}/references/language-ecosystems.md`.
> Unpacking into `install/` is the single most common shape in the corpus, so do
> not assume `src/`.

**Confirm provenance first (operating rule 6).** Propose the download as its own
approval, stating the exact URL and where it came from — `upstream official`,
`prior art` (name the `notes.txt`), `registry` (name the namespace), or
`search result / inferred`. Then:

- **Prefer HTTPS from the project's own host.** Plain `http://` gives no assurance
  the bytes are what upstream published; 42 installs in the corpus still use it, so
  seeing it in prior art is not endorsement. If only `http://` exists, say so and
  let the user decide.
- **Verify a checksum or signature when upstream publishes one**, and record it in
  `notes.txt`. The nuance that makes this worth doing: a checksum fetched from the
  **same host and path** as the tarball proves only that the download was not
  corrupted in transit — if that host is what you are worried about, it signs its
  own work. Value comes from a hash published somewhere separate: the release page,
  the VCS tag, a distro package, or a prior RCS `notes.txt`.
- Only 8 of ~381 downloading installs in the corpus record a checksum, so this is a
  rule here, not a description of existing practice.
- **Cross-check the version against the request.** If the file you found is not the
  version asked for, stop — do not install a neighbour because it downloaded cleanly.

Download the pristine tarball into `DIST/`, then unpack into `src/` (or into
`install/` if upstream's own installer manages its tree, as PALM does):
```bash
ROOT=/share/pkg.8/<pkg>/<version>
wget -O $ROOT/DIST/<file> <url>
sha256sum $ROOT/DIST/<file>          # compare against upstream's published value
tar -xf $ROOT/DIST/<file> -C $ROOT/src --strip-components=1
```

Keep `DIST/` pristine — it is the evidence of what was actually installed, which is
why operating rule 4 forbids deleting it.

## Step 5 — Build  →  delegate to the `scc-build` sub-agent (`install-agent:scc-build`)

> **Container builds have a hard host precondition.** If the package is built from
> a Singularity `.def` file (`singularity build --fakeroot`), that only works on
> `scc-i01` or `scc-i02`. Run `hostname` first. If you are not on one of them,
> **stop and tell the user this install cannot proceed here** — name the two
> nodes and say they need to start a session on one. Do **not** `ssh` there
> yourself (operating rule 5). A container that is *pulled* rather than built
> (`singularity pull docker://…`) has no such restriction and runs anywhere.
> Details: `${CLAUDE_PLUGIN_ROOT}/references/containers-singularity.md`.

> **Step 5 is often not a compile.** Pick the reference that matches the package:
> `references/install-styles.md` (compiled builds, measured shares),
> `${CLAUDE_PLUGIN_ROOT}/references/language-ecosystems.md` (Python/R/Perl/MATLAB),
> `${CLAUDE_PLUGIN_ROOT}/references/mpi-and-openmp.md`, `${CLAUDE_PLUGIN_ROOT}/references/gpu-and-cuda.md`,
> `${CLAUDE_PLUGIN_ROOT}/references/containers-singularity.md`. Arch-flag practice:
> `references/rcs-conventions.md`. If the build dies unexpectedly:
> `${CLAUDE_PLUGIN_ROOT}/references/job-failures.md`.

**Build out-of-tree in `build/`; `install/` receives only the finished
application.** The directories are a contract — `DIST/` the pristine archive,
`src/` the unpacked source, `build/` build artifacts **and the build log**,
`install/` what users get. Build output or a `build.log` sitting in `install/`
means the separation was lost. Roles table: `references/newpkg.md`.

```bash
ROOT=/share/pkg.8/<pkg>/<version>
cmake -S $ROOT/src -B $ROOT/build -DCMAKE_INSTALL_PREFIX=$ROOT/install
```

⚠️ **Accepted exception:** some build systems bake absolute paths or refuse an
out-of-tree build, and must be built inside `src/`. That is fine — take it, and
**record the reason in `notes.txt`** so the next installer does not undo it.

Propose the build commands first. On approval, hand `scc-build` everything it
needs to run non-interactively: the module-load lines, the build directory
(`$ROOT/build`, or `$ROOT/src` for the exception above), the
configure/cmake/make commands, the install prefix (`$ROOT/install`), and the log
path (`$ROOT/build/build.log`). It re-verifies the compute node, builds with
`-j$NSLOTS`, installs **into the package dir only**, applies permissions, and
returns a structured summary of what landed and any failures.

### Retrying a failed build — say what changed, and count

`scc-build` stops on the first hard failure and never improvises a fix, so re-planning
is **your** job. It is also invoked fresh each time and remembers nothing, which means
nothing but you can tell a real fix from another variation on the same idea. A build
that fails three different ways is progress; a build that fails the same way three
times is a loop, and from the inside the two look identical.

Before each re-delegation, state:

```
Retry <n> of <component> — first error: <the verbatim first error line>
  Same as previous attempt? yes / no
  Changed: <the one thing you changed>
  Why that should fix it: <one sentence>
```

- **If the first error is unchanged from the previous attempt, the fix did not work.**
  Do not stack another change on top; say so and reconsider the diagnosis.
- **After three failed attempts on the same component, stop and ask the user.** Report
  the first error, every approach tried, and what you would try next. Three failures is
  where a human should look — not where a fourth variant should be tried.
- **A retry is not a licence to widen scope.** A different upstream version, a disabled
  feature, or an extra flag is a *new* proposal under operating rules 1 and 6, not part
  of the retry — including in an unattended run.
- If the failure is a version floor or ceiling, `lib`/`lib64`, or a link error, read
  `${CLAUDE_PLUGIN_ROOT}/references/build-failures.md` before proposing the next attempt. Diagnosing
  before changing is what keeps attempt 2 from being attempt 1 with noise.

## Step 6 — Permissions (inside the package dir)

> Practice and rationale — including the license file, which belongs in
> `install/` at this point: `references/rcs-conventions.md`.

Files **world-readable, owner-writable only**; executables **world-executable**:
```bash
chmod -R u=rwX,go=rX $ROOT/install
chmod -R a+X $ROOT/install/bin
```
(`X` sets the execute bit only on directories and already-executable files.)

If the install produced `share/man` but no `man/`, symlink it — and **never set
`MANPATH`**; man pages resolve automatically with the symlink in place:
```bash
cd $ROOT/install && ln -s share/man man
```

## Step 7 — Modulefile

> the wiki's module-tree page (variable naming, the `SCC_<PKG>_*` set) and the modulefile
> step of its basic install page, plus `${CLAUDE_PLUGIN_ROOT}/references/lmod.md` (site functions)
> and `references/notes-and-modulefile-template.md` (every template field and
> what fills it). Note `<PKG>` is uppercased with hyphens → underscores:
> `aocl-blas` → `SCC_AOCL_BLAS_*`.

Complete the generated `modulefile.lua` (inside the package dir). It already has
the `help`/`whatis` blocks, the prereq guard (from your `newpkg` prereqs), and
`SCC_<PKG>_BASE/DIR`. Finish it:
- Uncomment/define the env vars the package actually provides (`SCC_<PKG>_BIN`,
  `_LIB`, `_INCLUDE`, `_LICENSE`, …); delete the ones that don't apply.
- `prepend_path("PATH", .../bin)` and `LD_LIBRARY_PATH` for any runtime libs —
  including the **SCC dependency lib dirs** the binary links against (see how
  `palm/25.10/modulefile.lua` prepends netcdf/fftw/python lib paths).
- Confirm `prereq(...)` lines match the real hard dependencies.

> Out-of-scope write — requires explicit approval. Expose the modulefile in the
> **test** tree via symlink (never copy):
> ```bash
> mkdir -p /share/module.8/test/<pkg>
> ln -s $ROOT/modulefile.lua /share/module.8/test/<pkg>/<version>.lua
> ```

## Step 8 — Test

> The wiki's test-writing guide is the procedure (the wiki index; see `wiki.md`) —
> `test.qsub` must print the literal word `Passed` **and nothing else**; PkgAutoTest
> fails a test that emits any other line. `references/testing-and-promotion.md` holds
> the harness internals.

In a clean scratch dir (`$TMPDIR` or `$ROOT/test`):
```bash
module use /share/module.8/test
module load <prereqs>
module --ignore-cache load <pkg>/<version>
```
`--ignore-cache` is needed because Lmod caches the module tree — a symlink created
moments ago may otherwise be invisible.

Run the package's smoke test / suite. Also fill in `test/test.qsub` (it ships as a
`xyz/0.0.0` stub): it must take a log path as `$1`, send all software output there
with `&>>`, print **only** `Passed`/`Error` on stdout, and write nothing into the
test directory — see the wiki's test-writing guide.

**Do not invent assertions — start from the shipped examples.** Every package's
`test/doc` is a symlink to newpkg's own doc directory, which carries per-type
guidance (`readme.bin` / `readme.lib` / `readme.gui`) and eight copy-adaptable
assertion snippets:

```bash
ls $SCC_NEWPKG_DIR/doc/        # or, equivalently, ls $ROOT/test/doc/
```

`shell_error.sh` is the usual starting point for an executable — it proves the
binary is on `PATH` and its shared libraries resolve. Pick by what the package
produces: `do_files_exist.sh`, `min_file_size.sh`, `compare_files.sh`,
`compare_dirs.sh`, `string_in_file.sh`, `file_type.sh`, `open_virtual_gui.sh`
(headless GUI). What each one asserts: the wiki's test-writing guide and the `readme.*` files in `test/doc`.

Also write `test/readme_test.txt` — how the test was constructed, who supplied any
sample data, and any pre-test setup (e.g. fetching a dataset). That is what lets the
next installer rebuild this test for the next version.

Record expected vs actual in the `Post install instructions > Tests` section of
`notes.txt`, noting any known/accepted failures (as the PALM notes do).

## Step 9 — Finalize & promote

> Promotion mechanics: the wiki's basic install page (check, test-load, publish). How to write the
> notes (transcript, not clean recipe): `references/rcs-conventions.md`.

- **Run `module_check` before proposing promotion.** It catches the defects that
  ship silently — a `SCC_<PKG>_*` variable pointing at a path that does not
  exist, world-writable files, files users cannot read or execute:
  ```bash
  module use /share/module.8/rcstools     # rcstools is not on the default MODULEPATH
  module load module_check
  module_check -c <pkg>/<version>          # or -p <path>/modulefile.lua
  ```
  **Clean output means clean; the exit code is always `0`, so read the output**
  rather than branching on `$?`. It works on unpublished modules — the
  `not published` line is informational. Details:
  `references/testing-and-promotion.md` and the wiki's basic install page.
- Complete every `notes.txt` section (Prerequisites, Building, Post-install
  Tests, Package configuration, Modulefile customization). Keep it honest:
  record what was actually run, skipped steps, and any failures.
- **Record AI provenance.** Add an `AI-ASSIST:` line to the `notes.txt` header
  block, directly under `INSTALLER:`:
  ```
  INSTALLER: <the staff member who ran and approved the install>
  AI-ASSIST: Claude Code <cli-version> / <model-id>, scc-install-from-source
  ```
  Rules:
  - **`INSTALLER:` stays the human.** Accountability for the install belongs to
    the person who approved each step, not the tool. `AI-ASSIST:` is additive.
  - **Get the version from the tool, not from memory:** run `claude --version`
    for the CLI string. For the model, use the exact ID (e.g.
    `claude-opus-5[1m]`). If you cannot determine either with certainty, write
    `unknown` — a guessed version is worse than an absent one, because someone
    debugging this install a year from now will trust it.
  - One line per session that materially edited the file. If a later session
    revises the install, append a second `AI-ASSIST:` line rather than
    overwriting the first, and update `UPDATED:`.

  Why the header and not a free-text remark: it makes the corpus auditable —
  `grep -l '^AI-ASSIST:' /share/pkg.8/*/*/notes.txt` finds every AI-assisted
  install, which is what you want when a tool turns out to have a systematic
  blind spot.
- Re-check permissions on the whole `$ROOT`.
- > Out-of-scope write — requires explicit approval. Promote the modulefile to
  > production once tests pass:
  > ```bash
  > mkdir -p /share/module.8/<pkg>
  > ln -s $ROOT/modulefile.lua /share/module.8/<pkg>/<version>.lua
  > ```

## Notes

- In `notes.txt`, keep the **four path variables at the top absolute**
  (`INSTALL_DIR="/share/pkg.8/<pkg>/<ver>/install"`) so the file is copy-paste
  reproducible, then **use the variables in the recipe body** rather than
  repeating full paths. Details: `references/rcs-conventions.md`.
- If the package needs a user-side setup step (PALM's `install_<pkg>.sh`), ship
  it under `install/scripts/`, version-stamp it, and document it in both the
  modulefile `help` and `notes.txt`.
