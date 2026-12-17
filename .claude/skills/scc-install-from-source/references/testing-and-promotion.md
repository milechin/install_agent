# Testing and promotion

What this covers: the `test/` directory, the PkgAutoTest harness, the staging module
tree, and the mechanics of promoting a module to production. **Facts only** — the
approval rules around these writes are in `SKILL.md`.

## The test/ directory

`newpkg` seeds `<pkg>/<version>/test/` with exactly two things (see
[newpkg.md](newpkg.md)):

- `test.qsub`, copied from `templates/template_test.qsub`
- `doc` — a **symlink** to newpkg's own `install/doc/`

`doc/` holds reusable assertion helpers and readmes:

```
compare_dirs.sh  compare_files.sh  do_files_exist.sh  file_type.sh
min_file_size.sh  open_virtual_gui.sh  shell_error.sh  string_in_file.sh
readme.bin  readme.gui  readme.lib  readme_test.txt
```

`template_test.qsub` in full:

```bash
#!/bin/bash -l

# N Logfile name ? first argument
LOG_FILE=$1
rm -f $LOG_FILE

module purge
module load xyz/0.0.0

# Run the executable as a minimal test.
xyz_command  &>> $LOG_FILE

# Check if command ran successfully
if [ $? -eq 0 ]; then
   echo "Passed"
else
   echo "Error"
fi

# Implement additional tests as appropriate.
# See doc/ for examples.
```

Three structural facts this encodes, because the harness depends on them:

1. `#!/bin/bash -l` — a **login** shell, required for `module` to be defined.
2. The log file path is **`$1`**, the first argument.
3. The script prints the literal word **`Passed`** on success. This string is the
   pass/fail signal (see below), not the exit code alone.

If a module has no `test/` directory (installs before mid-2023), `newpkg` ships a script
to create one:

```bash
module load newpkg
create_test_dir.sh
```

### Why test.qsub exists, and what reads it

`test.qsub` is not a personal smoke test — it is the input contract for **PkgAutoTest**,
a Nextflow pipeline RCS runs across the whole module tree to catch packages that have
silently stopped working. You do not need to run the pipeline to install a package, but
what it does explains every rule below. From its README
(`$SCC_PKGAUTOTEST_DIR/README.md`):

- It discovers `test.qsub` files across `/share/module.8`, submits each as an SGE job,
  and writes a `report_*.csv` row per module.
- **A test passes only if both hold:** the exit code from `test.qsub` is `0`, **and**
  only the word `Passed` appears in stdout. It literally counts occurrences —
  `tests_passed` is the number of times `Passed` appears, `tests_failed` the number of
  times `Error` does.
- **A stray line on stdout is therefore a failure**, even a helpful one. This is why
  rule 3 sends everything except `Passed`/`Error` to stderr or the log.
- `log_error_count` counts `error` in the log file but is **explicitly not used** for
  the pass/fail decision — so a program that prints the word "error" while succeeding
  will not be failed for it.
- Nextflow **copies each module's whole `test/` directory** into a per-job working
  directory before running, which is why rule 5 matters at scale: files written into
  `test/` get copied for every run, and the README notes working directories already
  consume "several dozen GB".
- It appends a few lines to its copy of `test.qsub`; they do not change how the job
  executes.

So the audience for this file is a machine that reads two things — the exit code and
the exact words on stdout. Write it accordingly.

### The five rules test.qsub must satisfy

From the RCS `Writing-Software-Tests` procedure — the harness depends on all five:

1. **Accept a log-file path as `$1`.** The template assigns it to `$LOG_FILE`. It can be
   run by hand with an absolute path: `sh test.qsub /path/to/my.log`, or submitted:
   `qsub -P <proj> /share/pkg.8/<pkg>/<ver>/test/test.qsub $(pwd)/my.log`.
2. **Send all software console output to `$LOG_FILE`**, using `&>>` so both stdout and
   stderr are appended. The harness captures this file for debugging. If a program insists
   on writing to the screen, redirect to a file, check it, then `cat` it into `$LOG_FILE`.
3. **Only `Passed` or `Error` may go to stdout.** Any additional output the script itself
   produces must go to **stderr**. The queue's output file is what the harness examines.
4. **Request the resources the module actually needs.** One core is enough for most
   software; some need `-pe omp N`, an MPI queue, a GPU, or extra memory. The template
   defaults to `#$ -P scv`.
5. **Write nothing into the test directory.** Direct output to `$TMPDIR`, either with the
   program's own output flag or by `cd $TMPDIR` first for programs that always write to
   the working directory. `bader/1.05` is the worked example of the `cd $TMPDIR` approach.

Example assertions and per-type guidance ship with `newpkg`, symlinked into every package's
`test/doc`:

```bash
module load newpkg
ls    $SCC_NEWPKG_DIR/doc/                   # what actually ships
less  $SCC_NEWPKG_DIR/doc/readme.bin         # per-type guidance: executables
less  $SCC_NEWPKG_DIR/doc/readme.lib         # libraries — build a program against it
less  $SCC_NEWPKG_DIR/doc/readme.gui         # GUI software
```

**Start from these rather than inventing assertions.** Each `.sh` is a short,
copy-adaptable snippet, not a library to call — open the one that matches what the
package produces and paste its body into `test.qsub`:

| Helper | Asserts |
|---|---|
| `shell_error.sh` | the executable runs without error — proves it is on `PATH` and its shared libraries resolve. The default choice for a binary |
| `do_files_exist.sh` | an expected output file or directory was created |
| `min_file_size.sh` | an output is at least N bytes — catches a program that opens a 0-byte file then dies |
| `compare_files.sh` | an output matches a reference file byte-for-byte (`cmp`) |
| `compare_dirs.sh` | two directories hold the same filenames and structure |
| `string_in_file.sh` | a keyword appears in an output file (`-w` for whole word) |
| `file_type.sh` | an output has the expected type/extension |
| `open_virtual_gui.sh` | starts an X virtual framebuffer on a random `DISPLAY` for headless GUI rendering |

⚠️ `readme_test.txt` is **not** general guidance despite the name — it is a template
for a file *you write into the package's `test/` directory*, recording how the test was
built, who supplied the sample data, and any pre-test setup (such as downloading a test
dataset) needed before `test.qsub` will run. Filling it in is what lets the next
installer rebuild the test for a new version.

⚠️ The RCS wiki points at `$SCC_NEWPKG_DIR/doc/bash_tests.txt`; **that file does not exist**
in the installed newpkg (the wiki also spells it `readme_tests.txt` where the shipped name is
`readme_test.txt`). List `doc/` rather than trusting either name.

A note when locating a module's directory: **`$SCC_<PKG>_DIR` is not consistent across the
corpus.** Only about half the modulefiles (298 of 549) append `/install` to the base, so the
variable points at `<pkg>/<version>/install` in some and `<pkg>/<version>` in others — it is
close to a coin flip, not a rule with old exceptions. **Always resolve it with
`module show <pkg>/<version>`** rather than assuming.

### Pre-flight: run as a bash script before submitting

Before queuing, run `test.qsub` directly to catch errors in seconds:

```bash
bash -l test.qsub $TMPDIR/test.log
```

`-l` matches the `#!/bin/bash -l` shebang so `module` is defined. Stdout shows
`Passed`/`Error` exactly as the harness sees it; `$TMPDIR/test.log` holds the software
output for debugging.

Two caveats: use a compute node (`qrsh`) if the module needs significant CPU or a GPU;
and if `module purge` inside the script causes a missing-dependency failure, fix the
`module load` lines in `test.qsub` — not in your shell.

Once it prints `Passed`, submit via PkgAutoTest's utility script `test_module.sh` as described below.

### When a submitted test never runs or gets killed

A job stuck in **`Eqw`** will never start. For a hand-written `test.qsub` the documented
causes are Windows CRLF line endings, a `cd` into a nonexistent path, and wrong directory
permissions — `qstat -j <id> | grep error` says which. A test killed with exit **137** points
at the wall clock, the OOM killer, or the process reaper. Both are diagnosed in
[job-failures.md](../../../references/job-failures.md).

## PkgAutoTest

`pkgautotest` is a Nextflow pipeline that runs `test.qsub` files as SGE jobs.

| | |
|---|---|
| Module | `pkgautotest` — resolves from `/share/module.9/rcstools` on the default `MODULEPATH` |
| Prereq | `nextflow` — enforced by `prereq("nextflow")`. **Load it as a separate `module load` command**: `module load nextflow pkgautotest` in one line fails, because the generated prereq guard evaluates before `nextflow` is in effect |
| Upstream | <https://github.com/bu-rcs/PkgAutoTest> |
| Entry points | `find_qsub.py`, `nf_pkgtest`, `test_module.sh` (on `PATH` via the module) |
| Pipeline | `$PKGTEST_SCRIPT` → `<install>/nextflow/pkgtest.nf` |

Note `rcstools` resolves from `/share/module.8` here for `module use`, while the default
`MODULEPATH` entry for `rcstools` is the `module.9` one — `test_module.sh` explicitly
does `module use /share/module.8/rcstools`.

### Testing one module

`scripts/test_module.sh` is the single-module convenience wrapper:

```bash
module purge
module use /share/module.8/rcstools
module load nextflow
module load pkgautotest

find_qsub.py -m <pkg>/<version> <pkg>.csv    # discover the test.qsub
nf_pkgtest <pkg>.csv                         # run it
```

`find_qsub.py` walks `module avail` output, locates each module's
`<pkg_dir>/<version>/test/test.qsub`, and reads `INSTALLER`, `INSTALLED` and the
category **out of `notes.txt`**. Its CSV columns:

```
module_name, version, module_name_version, module_pkg_dir, module_installer,
module_install_date, module_category, module_prereqs, test_path, qsub_options
```

This is a concrete dependency of the harness on `notes.txt` being filled in: an empty
`INSTALLER:` or `INSTALLED:` field shows up as empty columns in the test report.

`find_qsub.py --help` lists all its flags — including `--gpus-only` / `--no-gpus`, `--skip`
and `--exclusion`. The two this file uses are `-m <name>[,<name>|<name>/<ver>]` to restrict to
named modules and `-p /share/pkg.8` to restrict to one package root.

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
`clusterOptions "-P <project> -N nf_<module>_<version> <qsub_options>"`.

### Pass criterion

The pipeline is strict — a test is `PASSED` only if **all three** hold:

```bash
grep -c Passed results.txt   > 0     # at least one "Passed"
grep -c -v Passed results.txt == 0   # and NO other lines
EXIT_CODE == 0
```

`results.txt` is the job's **stdout**. So any extra line on stdout fails the test even
alongside a `Passed` — but output on **stderr** does not, which is why rule 3 above sends
the script's own diagnostics to stderr and the software's output to `$LOG_FILE`.

### Report

Each test emits `test_metrics.csv`; they are collected with `keepHeader` into
`report_<csv_input>`. The header:

```
job_number, hostname, qsub_file, test_result, module, tests_passed, tests_failed,
log_error_count, exit_code, installer, category, install_date, workdir
```

`installer`, `category` and `install_date` come from the module's `notes.txt`.

## module_check — validate the modulefile before promoting

`module_check` is an RCS tool that inspects a modulefile for the defects that are easy to
ship and hard to notice. Run it once the install is complete, before promotion.

```bash
module load module_check                     # rcstools; on the default MODULEPATH
module_check -c <pkg>/<version>              # a module Lmod can find
module_check -c <pkg>/<version> -p <path/to/modulefile.lua>   # or point at a file
```

It checks four things (per its own `README.md`), handling both `.lua` and `.tcl`:

1. an environment variable appears in `module show` output but is not defined;
2. a variable **is** defined but points at a file or directory that does not exist;
3. files or directories are **world-writable**;
4. files or directories a user needs are **not readable or executable**.

Those map onto the permission step — it is the mechanical check that the `chmod` recipe
actually took, across the whole tree rather than the parts you looked at.

**A clean module produces no output at all.** Findings look like this (from the
deliberately broken `modloadtest` fixtures):

```
These item(s) have permissions problems:
  .../install/worldwritable/world-writable.file: World-writable
  .../install/worldwritable/libfakelib-not-executable.so: Not executable

One or more environment variables are not valid files or directories.
  SCC_MODLOADTEST_LICENSE  -- /share/pkg.8/.../install/LICENSE.txt
```

⚠️ **The exit code is always `0`** — verified against clean and broken modules alike. It
is not a pass/fail signal, so **read the output**; a script that branches on `$?` here
will call every module healthy.

Two further notes:

- **It works on unpublished modules**, which is the point for this workflow — checking
  before promotion is exactly when the module is not yet published. It prints
  `The module <name> is not published. Check spelling...` and then runs the checks
  anyway. That line is informational, not a failure.
- If the module has unmet prereqs it reports `*** Module could not be loaded ***` and
  the Lmod error. Load the prereqs first, or the permission checks do not run.

## The staging tree

`/share/module.8/test` is a real category directory that is **not** on the default
`MODULEPATH` ([lmod.md](../../../references/lmod.md)), so a modulefile placed there is invisible to users but
loadable by anyone who opts in:

```bash
module purge
mkdir -p /share/module.8/test/<pkg>
ln -s /share/pkg.8/<pkg>/<version>/modulefile.lua /share/module.8/test/<pkg>/<version>.lua
module use /share/module.8/test
module --ignore-cache load <pkg>/<version>
```

`module use` **prepends**, so if the same `<pkg>/<version>` exists in both the test tree
and a production category, the test copy wins for that shell.

**`--ignore-cache` is needed here.** Lmod caches the module tree, so a symlink created
moments ago may be invisible to a plain `module load`. See [lmod.md](../../../references/lmod.md).

## Promotion

In both trees, the exposed entry is a **symlink to the package's own
`modulefile.lua`**, not a copy — so editing the modulefile in the package dir takes
effect immediately for the exposed module. The symlink may point into a different OS
generation: `/share/module.8/gis/palm/21.10.lua` targets
`/share/pkg.7/palm/21.10/modulefile.lua`.

```bash
# staging
ln -s /share/pkg.8/<pkg>/<version>/modulefile.lua /share/module.8/test/<pkg>/<version>.lua

# production
ln -s /share/pkg.8/<pkg>/<version>/modulefile.lua /share/module.8/<category>/<pkg>/<version>.lua
```

The `<category>` is one of the 12 `newpkg` categories, matching the modulefile's
`whatis("Categories: ...")`. These symlinks are the **only** writes an install makes
outside its own package directory; `SKILL.md` gates them on explicit approval.

When the package has no directory in that category yet, the RCS procedure creates it
group-writable so other staff can add versions later:

```bash
cd /share/module.8/<category>
mkdir <pkg>
chmod g+w <pkg>
```

Lmod's default version for a package is the highest version present unless a `default`
symlink exists in the module directory — e.g.
`/share/module.8/rcstools/pkgautotest/default -> <version>.lua`.

## Ask the tool

| Question | Command |
|---|---|
| What flags does the test discoverer take? | **`find_qsub.py --help`** |
| What assertion helpers ship with newpkg? | `ls $SCC_NEWPKG_DIR/doc/`, then `less` the `readme.*` files |
| What does the pipeline accept? | `grep -n '^params\.' $PKGTEST_SCRIPT` |
| How is a module currently exposed? | `module show <pkg>/<version>`, `ls -l /share/module.8/<category>/<pkg>/` |
| Which pkgautotest versions exist? | `module avail pkgautotest` |

This file documents what those don't say: the five rules `test.qsub` must satisfy, the exact
pass criterion, that `nextflow` must be loaded as its own command, and the promotion
mechanics.

## Verify these facts

Locate both tools through their module variables rather than version-pinned paths, and
match on patterns rather than line numbers, so these survive an upgrade:

```bash
module load newpkg
cat $SCC_NEWPKG_DIR/templates/template_test.qsub
ls  $SCC_NEWPKG_DIR/doc/
ls -l /share/pkg.8/palm/25.10/test/           # test.qsub + doc symlink

module load nextflow          # must be its own command — see the note below
module load pkgautotest
ls /share/module.8/rcstools/pkgautotest/      # installed versions + the default symlink
echo "$SCC_PKGAUTOTEST_DIR"; echo "$PKGTEST_SCRIPT"
cat  $SCC_PKGAUTOTEST_DIR/scripts/test_module.sh
grep -n 'module_name'  $SCC_PKGAUTOTEST_DIR/scripts/find_qsub.py   # CSV columns
grep -n '^params\.'    $PKGTEST_SCRIPT                             # pipeline parameters
grep -n 'TEST_RESULT=PASSED' -B4 $PKGTEST_SCRIPT                   # pass criterion
grep -n 'job_number, hostname' $PKGTEST_SCRIPT                     # report header

ls -l /share/module.8/gis/palm/                # promotion symlinks
```

## Further reading

| Source | Covers |
|---|---|
| `$SCC_PKGAUTOTEST_DIR/README.md` | **Why `test.qsub` exists and how it is judged** — the four pipeline steps, the `report_*.csv` columns, and the exact pass condition. Installed locally; read this rather than the repo |
| <https://github.com/bu-rcs/PkgAutoTest> | Upstream repo for the test harness (public) |
| `$SCC_NEWPKG_DIR/doc/` | The eight `*.sh` assertion snippets and `readme.bin`/`.lib`/`.gui` per-type guidance. (The wiki's `bash_tests.txt` is **not** among them — see the warning above) |
| `bu-rcs/software_installation` wiki → `Writing-Software-Tests`, `Module-Testing---Alma8` | **The authoritative `test.qsub` rules.** ⚠️ private wiki; see the `gh` recipe in [finding-prior-installs.md](finding-prior-installs.md) |
| <https://www.bu.edu/tech/support/research/system-usage/running-jobs/submitting-jobs/> | `qsub` directives available to `test.qsub` |
| <https://www.bu.edu/tech/support/research/system-usage/running-jobs/tracking-jobs/> | Tracking test jobs: `qstat`, `qacct` |
| <https://www.nextflow.io/docs/latest/> | Nextflow, which drives the pipeline |
