# Language ecosystems

What this covers: how language runtimes behave on the SCC — Python (pip prefixes, venv,
conda, multi-version libraries), R, Perl and MATLAB — plus the wrapper-script pattern used to
put an environment behind a normal command. **General SCC facts**; RCS's venv-over-conda
preference is flagged as convention.

For compiled builds see [install-styles.md](../skills/scc-install-from-source/references/install-styles.md).

## pip with a prefix

```bash
pip install --prefix=<prefix> <pkgs>
export PYTHONPATH=<prefix>/lib/python3.12/site-packages:$PYTHONPATH
```

`--prefix` needs no root, which is what makes it usable here. The resulting import path is
`<prefix>/lib/python<X.Y>/site-packages`, where `X.Y` is the version of the **loaded
`python3` module** — so the path is toolchain-dependent, and anything that puts it on
`PYTHONPATH` has to match the interpreter it was built against.

## venv

```bash
module load python3/<ver>
python3 -m venv <prefix>/<envname>          # or: virtualenv <name>
source <prefix>/<envname>/bin/activate
pip install ...
```

Needs no root, so it is available despite the
no-`sudo` constraint.

**Convention:** RCS documents venv as **preferred over conda** when the module exists to
provide programs rather than importable libraries — it installs faster and carries less
baggage. See [rcs-conventions.md](../skills/scc-install-from-source/references/rcs-conventions.md).

## conda environment

```bash
module load miniconda/<ver>
export CONDA_PKGS_DIRS=$TMPDIR/pkgs        # package cache -> node-local scratch
conda create -y --prefix <prefix>/<envname> python=<X.Y>
conda activate <prefix>/<envname>
conda install -y -c conda-forge -c bioconda <pkgs>
```

Five facts specific to this shape:

- **`--prefix` vs `--name`.** `--name` resolves against the `envs_dirs` configured in
  `.condarc` (`conda config --show envs_dirs`), which point into the user's own space.
  Placing an environment anywhere else requires `--prefix` with a full path.
- **`conda activate <envname>` by bare name resolves against `CONDA_ENVS_PATH`.** Without
  that variable set, the full prefix path is required. `/share/pkg.8/tesmall/2.0.8/modulefile.lua`
  shows a modulefile setting it.
- **A conda env can leak into other loaded modules** (notably `python3`). Two documented
  shapes: tell the user to activate it explicitly with an `LmodMessage` in the modulefile
  (`qiime2/2021.8`), or hide it behind a wrapper script (`epic2/0.0.52` — see below).
- **The prefix is baked into the environment, so it cannot be moved.** Console-script
  shebangs name the interpreter by absolute path: `head -1
  /share/pkg.8/fsl/6.0.7.8/install/bin/2to3` is
  `#!/share/pkg.8/fsl/6.0.7.8/install/bin/python3.11`. A venv does the same
  (`head -1 /share/pkg.8/boltz/0.4.1/install/boltz_env/bin/pip`). An environment built
  under a sandbox or any other path cannot be copied to its final location; it has to be
  rebuilt there, so a rehearsal elsewhere validates the procedure, not the artifact.
- **The user's site-packages come ahead of the environment's own.** With a user site
  directory present (`~/.local/lib/pythonX.Y/site-packages`, or wherever `PYTHONUSERBASE`
  points), a conda environment's `sys.path` lists it first, so a stray `pip install --user`
  package silently overrides what the environment provides. `PYTHONNOUSERSITE=1` removes it
  (checked with `miniconda/23.11.0`'s interpreter). `grep -lI PYTHONNOUSERSITE
  /share/pkg.8/*/*/modulefile.lua` shows whether any existing module sets it.

The package cache runs to multiple GB, and `CONDA_PKGS_DIRS` is how it is kept out of
`$HOME`. This is not tidiness: BU's storage documentation names `~/.cache` and `~/.local` —
specifically from pip installs — as frequent causes of users exhausting their home quota,
and past the hard limit you cannot write files at all, which includes being unable to log
in. Quota figures: [scc-environment.md](scc-environment.md).

The `LmodMessage` shape, from `qiime2/2021.8`:

```lua
if mode() == "load" then
LmodMessage([[------------   qiime2/2021.8:   ------------------
QIIME 2 is installed using a conda environment. After loading the module, run this
command to load the conda environment and access the software:
conda activate $SCC_QIIME2_DIR
To exit the conda environment use this command:
conda deactivate
--------------------------------------------------]])
end
```

## The wrapper-script pattern

Used for conda, venv and container-based software alike: a shim named **exactly like the
program it fronts, with no `.sh` extension**, so a user runs a normal command instead of
activating anything. The canonical form locates itself rather than hard-coding paths:

```bash
#!/bin/bash -l
module purge
module load <needed modules>            # add &> /dev/null to keep output quiet
SCRIPT_DIR="$( cd -- "$( dirname -- "${BASH_SOURCE[0]}" )" &> /dev/null && pwd )"
source $SCRIPT_DIR/../<env>/bin/activate     # venv
# or: conda activate $SCRIPT_DIR/../<env>    # conda
exec <real program> "$@"
```

`"$@"` forwards all arguments; `$SCRIPT_DIR` avoids baking `/share/pkg.8/...` paths into the
script; `#!/bin/bash -l` is required for `module` to exist at all. Worked examples:
`epic2/0.0.52` (conda), `cget/0.2.0` (venv). Once the first wrapper exists, additional ones
are mechanical.

Container installs use the same pattern around a `.sif` — see
[containers-singularity.md](containers-singularity.md).

## Python libraries for multiple interpreter versions

Modules like `pytorch` and `tensorflow` expose libraries to several `python3` modules **and**
to users' conda environments at once. The documented shape:

- Pick the newest `python3` module for each target minor version, and `pip install
  --prefix=<prefix>` once per version.
- CPU/GPU variants get suffixed lib dirs: `install/lib/python3.9` and
  `install/lib/python3.9-gpu`.
- In `install/bin`, replace hard-coded interpreter shebangs with `#!/bin/env python` so the
  script follows whichever Python is loaded.
- Install the **SCC Python version resolver** so Python finds the right library path at
  runtime: create `<prefix>/lib/SCC`, symlink the resolver into it, and add
  `prepend_path("PYTHONPATH", pathJoin(base,"lib","SCC"))` to the modulefile.

  The resolver lives at `/share/pkg.7/scc_module_package/python/sitecustomize.py` — verified
  present, and note there is **no `pkg.8` copy**, so this is one of the cross-generation
  dependencies described in [scc-environment.md](scc-environment.md).

`pytorch/1.13.1` (in `/share/pkg.7`) is the worked example. Compute-capability thresholds for
GPU builds of these frameworks: [gpu-and-cuda.md](gpu-and-cuda.md).

## R packages

```bash
module load R/<ver>
R CMD INSTALL -l <lib-dir> <pkg>
```

Rare in this corpus. Note R is one of the packages RCS deliberately
excludes from Spack-based installs because of local customization.

## MATLAB-based software

Per RCS's wiki, MATLAB software is generally written as `.m` scripts; those need to be on
`MATLABPATH`, with no compilation at all:

```lua
prepend_path("MATLABPATH", "/share/pkg.8/<pkg>/<version>/install/<dir>")
```

`conn/21.a` (in `/share/pkg.7`) is the worked example.

## Perl

RCS maintains a dedicated procedure for Perl modules — see the wiki's `Perl` page, the longest language-specific page they have. Perl is also excluded from
Spack-based installs.

## When installing software

Task-specific notes for the install workflow — the facts above stand on their own.

- **The prefix is the package dir.** `pip install --prefix=$INSTALL_DIR`,
  `conda create --prefix $INSTALL_DIR/<env>`, `python3 -m venv $INSTALL_DIR/<env>`,
  `R CMD INSTALL -l $INSTALL_DIR`.
- **The modulefile must set `CONDA_ENVS_PATH`** for a conda-env package, or users cannot
  `conda activate` by bare name.
- **Build the environment at its final path** — never in a sandbox and copy it across
  (shebangs, above).
- **Wrapper scripts go in `$INSTALL_DIR/bin`**, one per user-facing executable, so the
  environment stays hidden. Container installs use the same shape around a `.sif` —
  [containers-singularity.md](containers-singularity.md).
- **Redirect caches to `$TMPDIR`** (`CONDA_PKGS_DIRS`, `PIP_CACHE_DIR`) during the build;
  they run to multiple GB.
- **Prefer a venv over conda** where the module provides programs rather than importable
  libraries — [rcs-conventions.md](../skills/scc-install-from-source/references/rcs-conventions.md).
- **How common each shape is** in the corpus, and how to find precedents:
  [install-styles.md](../skills/scc-install-from-source/references/install-styles.md) and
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
| Which interpreters are installed? | `module avail python3`, `module avail miniconda`, `module avail R` |
| Where will `pip --prefix` put things? | `python3 -c 'import sysconfig; print(sysconfig.get_paths()["purelib"])'` |
| conda env options | `conda create --help`, `conda config --show envs_dirs` |
| How do other packages expose a conda env? | `grep -lI CONDA_ENVS_PATH /share/pkg.8/*/*/modulefile.lua` |

This file documents what those don't say: that `--prefix` is required rather than `--name`,
that the modulefile must set `CONDA_ENVS_PATH`, the wrapper-script pattern, and the SCC
Python version resolver.

## Verify these facts

```bash
cd /share/pkg.8
grep -lIi  'pip install'          */*/notes.txt | wc -l
grep -lIiE 'python3? -m venv|virtualenv ' */*/notes.txt | wc -l
grep -lIi  'conda create'         */*/notes.txt | wc -l
grep -lIi  'R CMD INSTALL'        */*/notes.txt | wc -l
grep -lI 'CONDA_ENVS_PATH' */*/notes.txt          # which installs set it, and how many
ls /share/pkg.7/scc_module_package/python/sitecustomize.py
module avail python3; module avail miniconda; module avail R
grep -lI 'CONDA_ENVS_PATH' /share/pkg.8/*/*/modulefile.lua       # precedents
head -1 /share/pkg.8/fsl/6.0.7.8/install/bin/2to3                 # shebang = the install prefix (conda)
head -1 /share/pkg.8/boltz/0.4.1/install/boltz_env/bin/pip        # same for a venv
/share/pkg.8/miniconda/23.11.0/install/bin/python -c 'import site; print(site.ENABLE_USER_SITE)'                       # True
PYTHONNOUSERSITE=1 /share/pkg.8/miniconda/23.11.0/install/bin/python -c 'import site; print(site.ENABLE_USER_SITE)'    # False
grep -lI 'PYTHONNOUSERSITE' /share/pkg.8/*/*/modulefile.lua       # modules that set it
```

## Further reading

| Page | Covers |
|---|---|
| <https://www.bu.edu/tech/support/research/software-and-programming/common-languages/python/> | Python on the SCC: modules, virtual environments, pip |
| <https://www.bu.edu/tech/support/research/software-and-programming/common-languages/r/> | R and installing R packages |
| <https://www.bu.edu/tech/support/research/system-usage/using-file-system/storage-quotas/> | Why caches go to `$TMPDIR` |
| `bu-rcs/software_installation` wiki → `Python-Software` | **The authoritative source for the conda/venv/wrapper/resolver patterns above** |
| `bu-rcs/software_installation` wiki → `Perl`, `Installing-Matlab-based-software` | Language-specific procedures |

⚠️ The wiki pages are in a **private** repo — read them with the `gh` recipe in
[finding-prior-installs.md](../skills/scc-install-from-source/references/finding-prior-installs.md).
