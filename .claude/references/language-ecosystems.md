# Language ecosystems

What this covers: how Python behaves on the SCC — pip prefixes, venv, conda, and the traps
that come with each. **General SCC facts**; RCS's venv-over-conda preference is flagged as
convention.

## Where the procedures live

Most of the language-specific install procedures are on the wiki ([wiki.md](wiki.md) says how
to read them):

| Topic | Wiki page |
|---|---|
| A conda-environment module and its activation; a venv module for programs, not libraries; wrapper scripts; libraries for several Python versions and the SCC Python version resolver | `Python-Software` |
| Installing an R package into an R module, including system-library dependencies | `Installing-R-Packages` |
| Installing Perl, installing CPAN packages into a Perl module | `Perl` |
| MATLAB-based software and `MATLABPATH` | `Installing-Matlab-based-software` |

R and Perl are deliberately excluded from Spack-based installs because of local
customization.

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
  (`qiime2/2021.8`), or hide it behind a wrapper script (`epic2/0.0.52`; the wrapper is on the wiki's `Python-Software` page).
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

## When installing software

Task-specific notes for the install workflow — the facts above stand on their own.

- **The prefix is the package dir.** `pip install --prefix=$INSTALL_DIR`,
  `conda create --prefix $INSTALL_DIR/<env>`, `python3 -m venv $INSTALL_DIR/<env>`.
- **The modulefile must set `CONDA_ENVS_PATH`** for a conda-env package, or users cannot
  `conda activate` by bare name.
- **Build the environment at its final path** — never in a sandbox and copy it across
  (shebangs, above).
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
that the modulefile must set `CONDA_ENVS_PATH`, and the traps around baked-in prefixes and
the user's site-packages.

## Verify these facts

```bash
cd /share/pkg.8
grep -lIi  'pip install'          */*/notes.txt | wc -l
grep -lIiE 'python3? -m venv|virtualenv ' */*/notes.txt | wc -l
grep -lIi  'conda create'         */*/notes.txt | wc -l
grep -lI 'CONDA_ENVS_PATH' */*/notes.txt          # which installs set it, and how many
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
| [wiki.md](wiki.md) | The wiki pages for Python, R, Perl and MATLAB installs |
