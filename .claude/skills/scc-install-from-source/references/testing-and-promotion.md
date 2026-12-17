# Testing and promotion

What this covers: the facts about testing and promotion that the RCS wiki does not state —
how PkgAutoTest is built and what it records, what `module_check` reports, and the
module-version default. **Facts only** — the approval rules around these writes are in
`SKILL.md`.

## Where the procedure lives

The procedure is on the wiki ([wiki.md](../../../references/wiki.md) says how to read it):

| Topic | Wiki page and section |
|---|---|
| What `newpkg` puts in `test/`, the rules `test.qsub` must satisfy, the helper scripts and readmes in `test/doc`, running a test by hand, what PkgAutoTest checks, `test_module.sh` | `Writing-Software-Tests` |
| `module_check`, the staging tree in `/share/module.8/test`, test-loading with `--ignore-cache`, publishing with the category symlink, creating the package directory in a category | `Basics: How to Install a Software Module (Basics)`, steps 10 to 12 |
| Why `test` and `rcstools` are not on the default `MODULEPATH`, and how `module use` orders paths | `Lmod-and-the-SCC-Module-Tree`, "Categories and MODULEPATH" |
| A test job that never runs or is killed | [job-failures.md](../../../references/job-failures.md) |

Read the wiki pages before proposing the test and promote steps.

## PkgAutoTest

`pkgautotest` is a Nextflow pipeline that runs every module's `test.qsub` as an SGE job.

| | |
|---|---|
| Module | `pkgautotest`, in the `rcstools` category (**not** on the default `MODULEPATH`; `module use /share/module.8/rcstools` first) |
| Prereq | `nextflow`, enforced by `prereq("nextflow")`. **Load it as a separate `module load` command**: `module load nextflow pkgautotest` on one line fails, because the generated prereq guard evaluates before `nextflow` is in effect |
| Upstream | <https://github.com/bu-rcs/PkgAutoTest> |
| Entry points | `find_qsub.py`, `nf_pkgtest`, `test_module.sh` (on `PATH` via the module) |
| Pipeline | `$PKGTEST_SCRIPT` → `<install>/nextflow/pkgtest.nf` |

### What `find_qsub.py` reads

`find_qsub.py` walks `module avail` output, locates each module's
`<pkg_dir>/<version>/test/test.qsub`, and reads `INSTALLER`, `INSTALLED` and the category
**out of `notes.txt`**. Its CSV columns:

```
module_name, version, module_name_version, module_pkg_dir, module_installer,
module_install_date, module_category, module_prereqs, test_path, qsub_options
```

An empty `INSTALLER:` or `INSTALLED:` field in `notes.txt` therefore shows up as empty
columns in the test report. `find_qsub.py --help` lists all its flags (`-m` to restrict to
named modules, `-p` to restrict to one package root, `--gpus-only`, `--no-gpus`, `--skip`,
`--exclusion`).

### Pipeline parameters

From `pkgtest.nf`:

| Parameter | Default | Meaning |
|---|---|---|
| `params.csv_input` | `""` | CSV from `find_qsub.py` |
| `params.executor` | `sge` | Nextflow executor |
| `params.errorStrategy` | `ignore` | Keep testing other modules after a failure |
| `params.project` | `rcstest` | The `-P` project jobs are charged to |
| `params.keep_passed` | `true` | Keep the working dir of passing tests |

Each test is submitted with
`clusterOptions "-P <project> -N nf_<module>_<version> <qsub_options>"`. A `-P`, `-j` or
`-N` in the `test.qsub` options is replaced by the pipeline's own.

### Pass criterion and report

A test is `PASSED` only if **all three** hold: at least one stdout line contains `Passed`,
no stdout line lacks it, and the exit code is `0`. `results.txt` is the job's **stdout**;
stderr is not examined.

Each test emits `test_metrics.csv`; they are collected into `report_<csv_input>`:

```
job_number, hostname, qsub_file, test_result, module, tests_passed, tests_failed,
log_error_count, exit_code, installer, category, install_date, workdir
```

`log_error_count` counts `error` in the log file but is **not** used for the pass/fail
decision. `installer`, `category` and `install_date` come from the module's `notes.txt`.

## module_check

`module_check` (the `rcstools` category; `module use /share/module.8/rcstools` first)
checks four things, per its own `README.md`, for both `.lua` and `.tcl` modulefiles:

1. an environment variable appears in `module show` output but is not defined;
2. a variable **is** defined but points at a file or directory that does not exist;
3. files or directories are **world-writable**;
4. files or directories a user needs are **not readable or executable**.

- **A clean module produces no output at all.**
- **The exit code is always `0`**, for clean and broken modules alike. Read the output; a
  script that branches on `$?` calls every module healthy.
- **It works on unpublished modules.** It prints `The module <name> is not published.
  Check spelling...` and runs the checks anyway. The line is informational.
- With unmet prereqs it reports `*** Module could not be loaded ***` and the Lmod error,
  and the permission checks do not run. Load the prereqs first.

## Default version

Lmod's default version for a package is the highest version present unless a `default`
symlink exists in the module directory, for example
`/share/module.8/rcstools/pkgautotest/default -> <version>.lua`.

## Ask the tool

| Question | Command |
|---|---|
| What flags does the test discoverer take? | **`find_qsub.py --help`** |
| What does the pipeline accept? | `grep -n '^params\.' $PKGTEST_SCRIPT` |
| How is a module currently exposed? | `module show <pkg>/<version>`, `ls -l /share/module.8/<category>/<pkg>/` |
| Which pkgautotest versions exist? | `module use /share/module.8/rcstools; module avail pkgautotest` |

## Verify these facts

```bash
module use /share/module.8/rcstools
module load nextflow          # must be its own command
module load pkgautotest
ls /share/module.8/rcstools/pkgautotest/      # installed versions + the default symlink
echo "$SCC_PKGAUTOTEST_DIR"; echo "$PKGTEST_SCRIPT"
cat  $SCC_PKGAUTOTEST_DIR/scripts/test_module.sh
grep -n 'module_name'  $SCC_PKGAUTOTEST_DIR/scripts/find_qsub.py   # CSV columns
grep -n '^params\.'    $PKGTEST_SCRIPT                             # pipeline parameters
grep -n 'TEST_RESULT=PASSED' -B4 $PKGTEST_SCRIPT                   # pass criterion
grep -n 'job_number, hostname' $PKGTEST_SCRIPT                     # report header
```

## Further reading

| Source | Covers |
|---|---|
| `$SCC_PKGAUTOTEST_DIR/README.md` | How `test.qsub` is judged: the pipeline steps, the `report_*.csv` columns, the pass condition. Installed locally |
| <https://github.com/bu-rcs/PkgAutoTest> | Upstream repo for the test harness |
| <https://www.bu.edu/tech/support/research/system-usage/running-jobs/submitting-jobs/> | `qsub` directives available to `test.qsub` |
| <https://www.bu.edu/tech/support/research/system-usage/running-jobs/tracking-jobs/> | Tracking test jobs: `qstat`, `qacct` |
| <https://www.nextflow.io/docs/latest/> | Nextflow, which drives the pipeline |
