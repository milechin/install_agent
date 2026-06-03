---
name: scc-install-from-source
description: >
  Install software from source on the BU Shared Computing Cluster (SCC) into
  /share/pkg.8 following RCS staff conventions: scaffold the package with the
  `newpkg` tool, resolve module prerequisites, build inside an interactive job,
  fill in the generated modulefile.lua and notes.txt, set permissions, test via
  the module.8/test tree, and promote to production. Use when asked to
  install/build/compile a package from source on the SCC, add a new version of
  an existing /share/pkg.8 package, or write an SCC modulefile. Assumes Claude
  is already running inside an interactive job on a compute node.
---

# SCC source install (RCS staff)

Playbook for installing software **from source** on the BU SCC into
`/share/pkg.8`, exposed to users via Lmod modulefiles. Audience: RCS staff.

## Operating rules (REQUIRED — do not skip)

1. **Approve every step.** Work one step at a time. Before executing any step,
   present a concise **proposed plan** — the exact commands you will run and the
   files you will create/change — and **wait for the user to approve or amend**.
   Do not run a step's commands until approved. After executing, report results,
   then propose the next step. Never run the whole workflow autonomously.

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

All four rules apply to every step below — the per-step plan must flag any
out-of-scope path it touches, contain no privileged commands, and surface any
delete as its own approval-gated step.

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
- `newpkg` still *reads* prior metadata from the real `/share/pkg.8/<pkg>`
  (category/desc/url/keywords) read-only — that's expected and harmless.
- The write-scope rule still applies, scoped to the sandbox package dir; the
  sandbox `module.8` symlinks are the only "out-of-scope" writes and are safe to
  approve since they live in the sandbox.
- Default is **production** (`/share/...`). Only use sandbox roots when the user
  asks for a practice/dry run.

## Reference first

The best reference for "how we do it" is a completed install of the same or a
related package. **Read a prior `notes.txt` first** — it is both the recipe and
the historical record. Canonical worked example: `/share/pkg.8/palm/25.10/`
(`notes.txt` = recipe, `modulefile.lua` = env-var/prereq conventions).

## Hard preconditions (check before proposing step 1)

1. **Must be on a compute node, not a login node.** Builds never run on login
   nodes. Verify the interactive job:
   ```bash
   echo "host=$(hostname)  NSLOTS=${NSLOTS:-UNSET}"
   ```
   If `NSLOTS` is unset or the host is a login node (`scc1`, `scc2`, `scc4`,
   `scc-ondemand*`, `geo`, etc.), **stop** and tell the user to start an
   interactive job (`qrsh`) and launch Claude inside it. The user sets this up.
2. `NSLOTS` is the core count for every parallel build — use `make -j$NSLOTS`,
   `%make_options -j $NSLOTS`, etc. Never hardcode a job count.

## Step 1 — Research (read-only)

- List existing installs: `ls /share/pkg.8/<pkg>/`, then read the most recent
  `notes.txt`. Reuse its prerequisites, compiler choice, and quirks.
- Find the upstream source URL and the target version's tarball.
- **Compiler choice:** follow what the prior `notes.txt` / upstream docs specify.
  If unspecified, default to the **system gcc**. Discover toolchains and
  dependency modules with `module avail <name>` / `module spider <name>`.
- *Propose:* the package, version, source URL, prerequisites, and compiler you
  intend to use → get approval before scaffolding.

## Step 2 — Scaffold with `newpkg` (do NOT hand-create the layout)

> Out-of-scope write: `newpkg` creates the package directory under
> `/share/pkg.8`. Propose the exact answers and get approval before running it.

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

`newpkg` prompts, in order:

| Prompt | Notes |
|--------|-------|
| Package Name | forced lowercase |
| Package Version | rejects blank / existing version |
| Package Category | one of: programming, libraries, statistics, math-eng, bioinformatics, chemistry, gis, imaging, visualization, utilities, hadoop, machine-learning |
| Package Short Desc | pre-filled from prior install |
| Package Prereqs | space/comma list of `mod/ver`; `none`/blank for none. Drives the modulefile prereq guard. |
| Package URL | pre-filled from prior install |
| Package Keywords | pre-filled; OS + category auto-prepended |

`newpkg` is **interactive** (`read` prompts). Preferred: let the user run it, or
run it yourself and answer each prompt. Only feed it non-interactively
(`printf '%s\n' name ver cat desc prereqs url keywords | newpkg`) when every
value is valid — invalid category/version re-prompt, and piped values overwrite
the pre-filled desc/url/keywords.

Resulting tree at `/share/pkg.8/<pkg>/<version>/` (your writable scope):

| Path | Purpose |
|------|---------|
| `DIST/` | Pristine upstream source tarballs. |
| `src/` | Unpacked / staged source. |
| `build/` | Out-of-tree build dir (cmake/autotools). |
| `install/` | The install prefix (`--prefix`). |
| `test/` | Scratch for post-install tests (seeded with `test.qsub`, `doc/`). |
| `notes.txt` | Generated recipe/record — you fill in Building & Post-install. |
| `modulefile.lua` | Generated scaffold — you complete env vars and paths. |

Create `install/scripts/` (inside the package dir) if the package ships a
user-side setup script.

## Step 3 — Resolve prerequisites

`module load` the dependency modules the build needs (compiler, MPI, math/IO
libs) and record the exact `module load` lines in the `Prerequisites` section of
`notes.txt`. Prefer SCC modules over system libraries for reproducibility. If a
dependency has no module, build it from source into the package dir (no `sudo`,
no OS package manager — see operating rule 3).

## Step 4 — Download & unpack (writes inside the package dir)

Download the pristine tarball into `DIST/`, then unpack into `src/` (or into
`install/` if upstream's own installer manages its tree, as PALM does):
```bash
ROOT=/share/pkg.8/<pkg>/<version>
wget -O $ROOT/DIST/<file> <url>
tar -xf $ROOT/DIST/<file> -C $ROOT/src --strip-components=1
```

## Step 5 — Build  →  delegate to the `scc-build` sub-agent

Propose the build commands first. On approval, hand `scc-build` everything it
needs to run non-interactively: the module-load lines, the build directory, the
configure/cmake/make commands, the install prefix (`$ROOT/install`), and the log
path (`$ROOT/install/build.log`). It re-verifies the compute node, builds with
`-j$NSLOTS`, installs **into the package dir only**, applies permissions, and
returns a structured summary of what landed and any failures. Retry it
independently if a step needs adjustment.

## Step 6 — Permissions (inside the package dir)

Files **world-readable, owner-writable only**; executables **world-executable**:
```bash
chmod -R u=rwX,go=rX $ROOT/install
chmod -R a+X $ROOT/install/bin
```
(`X` sets the execute bit only on directories and already-executable files.)

## Step 7 — Modulefile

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

In a clean scratch dir (`$TMPDIR` or `$ROOT/test`):
```bash
module use /share/module.8/test
module load <prereqs>
module load <pkg>/<version>
```
Run the package's smoke test / suite. Record expected vs actual in the
`Post install instructions > Tests` section of `notes.txt`, noting any
known/accepted failures (as the PALM notes do).

## Step 9 — Finalize & promote

- Complete every `notes.txt` section (Prerequisites, Building, Post-install
  Tests, Package configuration, Modulefile customization). Keep it honest:
  record what was actually run, skipped steps, and any failures.
- Re-check permissions on the whole `$ROOT`.
- > Out-of-scope write — requires explicit approval. Promote the modulefile to
  > production once tests pass:
  > ```bash
  > mkdir -p /share/module.8/<pkg>
  > ln -s $ROOT/modulefile.lua /share/module.8/<pkg>/<version>.lua
  > ```

## Notes

- Use absolute `/share/pkg.8/...` paths in `notes.txt` so the record is
  copy-paste reproducible.
- If the package needs a user-side setup step (PALM's `install_<pkg>.sh`), ship
  it under `install/scripts/`, version-stamp it, and document it in both the
  modulefile `help` and `notes.txt`.
