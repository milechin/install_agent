# Module install driven by `module_input.yaml`

What this covers: when a filled-in `module_input.yaml` is provided, how to drive a
complete module install from it — field by field — without needing prior notes. This
is the agent's primary workflow reference for yaml-driven installs.

The yaml file lives in the install_module tools directory or is supplied by the user.
Template: `tools/module_input.yaml`. Driver script: `tools/run_newpkg.sh`.

---

## `module_input.yaml` field reference

All fields and what they drive:

| Field | Drives |
|---|---|
| `module_name` | newpkg prompt 1; `SCC_<UPPER_NAME>_*` env var prefix; notes.txt header; symlink paths |
| `version` | newpkg prompt 2; directory paths throughout |
| `category` | newpkg prompt 3; `/share/module.8/<category>/` symlink path. **`rcstools` and `test` are not accepted by newpkg** — `run_newpkg.sh` handles this automatically by scaffolding with `utilities` then patching `whatis` back. |
| `short_description` | newpkg prompt 4; `whatis("Description: ...")` and `help()` block |
| `prereqs` | newpkg prompt 5; prereq guard in modulefile.lua; Prerequisites section of notes.txt |
| `url` | newpkg prompt 6; `whatis("URL: ...")` and notes.txt Package URL |
| `keywords` | newpkg prompt 7; `whatis("Keywords: ...")`. newpkg prepends `<os-tag>, <category>` automatically — do not double-include them |
| `source_url` | Fetch step: the URL to wget or git clone from. Value may read `"https://... (git clone, tag vX.Y.Z)"` to indicate git clone |
| `tarball` | Filename to download into DIST/. `"n/a"` if git clone |
| `source_dir` | Subdirectory created inside src/ after extract. `"n/a"` if git clone or if source lands flat |
| `extract_cmd` | tar flags, e.g. `"xjf"`. `"n/a"` if git clone |
| `configure_flags` | Extra flags for `./configure` (autotools). `"n/a"` if not applicable |
| `extra_lib_paths` | Additional `LD_LIBRARY_PATH` entries in the modulefile (space-separated) |
| `extra_share_dirs` | Subdirectories inside unpacked source to copy to `$INSTALL_DIR/share/` (e.g. `misc`, `examples`) |
| `verify_cmd` | Command to run after install to confirm the binary works (e.g. `minimap2 --version`) |
| `expose_bin` | `yes` → activate `SCC_<NAME>_BIN` and `prepend_path("PATH", ...)` in modulefile |
| `expose_lib` | `yes` → activate `SCC_<NAME>_LIB` and `prepend_path("LD_LIBRARY_PATH", ...)` |
| `expose_include` | `yes` → activate `SCC_<NAME>_INCLUDE` |
| `expose_data` | `yes` → activate `SCC_<NAME>_DATA` |
| `expose_examples` | `yes` → activate `SCC_<NAME>_EXAMPLES` (points to `share/examples`) |
| `expose_license` | `yes` → activate `SCC_<NAME>_LICENSE`; `no` → comment the line out |
| `reference_test_dir` | If set, copy test files from this path into the new `test/` dir instead of writing from scratch |
| `module8_category` | The `/share/module.8/<category>/` directory for the publish symlink (may differ from `category` when category is `rcstools` or `test`) |

---

## Complete 15-step workflow

Follows `install_module_guide.md`. Substitute actual values from yaml fields throughout.

**Step 1 — Navigate to the package root**

```bash
cd /share/pkg.8
```

**Step 2 — Scaffold with newpkg via the yaml driver**

Always pass an absolute path — `run_newpkg.sh` does `cd /share/pkg.8` before parsing:

```bash
bash /absolute/path/to/run_newpkg.sh /absolute/path/to/module_input.yaml
```

Verify the directory was created:

```bash
ls /share/pkg.8/<module_name>/<version>/   # DIST build install src test notes.txt modulefile.lua
```

Full newpkg behavior: `references/newpkg.md`.

**Step 3 — Set path variables**

```bash
MODULE_DIR="/share/pkg.8/<module_name>/<version>/"
INSTALL_DIR="/share/pkg.8/<module_name>/<version>/install"
SRC_DIR="/share/pkg.8/<module_name>/<version>/src"
BUILD_DIR="/share/pkg.8/<module_name>/<version>/build"
```

**Step 4 — Load prerequisites**

From `prereqs` field. If empty, skip.

```bash
module --ignore-cache load <prereq_module>/<version>
```

Record the exact `module load` lines in the Prerequisites section of notes.txt.

**Step 5 — Navigate to DIST and fetch source**

Confirm `source_url` provenance (operating rule 6) before fetching.

_Tarball fetch_ (when `tarball` is not `n/a`):

```bash
cd $MODULE_DIR/DIST
wget <source_url>
tar <extract_cmd> <tarball> -C $SRC_DIR
```

_Git clone_ (when `source_url` contains "git clone"):

```bash
cd $SRC_DIR
git clone <repo_url> .
git fetch --tags
git checkout <tag>
```

Before cloning, verify the tag exists on the remote: `git ls-remote --tags <repo_url> | grep <tag>`.
If the tag is missing, it must be created and pushed by the repo owner before the install can proceed.
For git clone there is no tarball to keep in DIST/ — note this in notes.txt.

**Step 6 — Navigate to source directory**

When `source_dir` is not `n/a`:

```bash
cd $SRC_DIR/<source_dir>
```

**Step 7 — Build and install**

Pick the build pattern that matches the package. Common patterns:

_Autotools_ (when `configure_flags` is not `n/a`):

```bash
./configure <configure_flags> --prefix=$INSTALL_DIR
make -j$NSLOTS
make install
```

_Plain Makefile, manual copy_:

```bash
make -j$NSLOTS
mkdir -p $INSTALL_DIR/bin
cp <executable> $INSTALL_DIR/bin
cp LICENSE* $INSTALL_DIR
```

_Script-only install_ (no build step — just copy to install/):

```bash
mkdir -p $INSTALL_DIR/bin
cp <script(s)> $INSTALL_DIR/bin
chmod +x $INSTALL_DIR/bin/<script>
cp LICENSE* $INSTALL_DIR 2>/dev/null || true
```

For other build systems (cmake, prebuilt tarball, language runtime, container):
`references/install-styles.md`, `.claude/references/language-ecosystems.md`.

**Step 8 — Copy extra share directories**

From `extra_share_dirs` field. If empty, skip.

```bash
mkdir -p $INSTALL_DIR/share
cp -r <extra_share_dirs> $INSTALL_DIR/share
```

**Step 9 — Verify the installation**

From `verify_cmd` field:

```bash
export PATH=$INSTALL_DIR/bin:$PATH
<verify_cmd>
```

**Step 10 — Set permissions**

```bash
chmod -R u=rwX,go=rX $INSTALL_DIR
chmod -R a+X $INSTALL_DIR/bin
```

**Step 11 — Fill in notes.txt**

See the *notes.txt filling* section below.

**Step 12 — Fill in modulefile.lua**

See the *modulefile.lua filling* section below.

**Step 13 — Set up test directory and run tests**

See the *test.qsub structure* section below.

When `reference_test_dir` is set, copy from it instead of writing from scratch:

```bash
cd $MODULE_DIR/test
cp -r <reference_test_dir>/* .
# then edit test.qsub to update the module version
```

Run the test manually:

```bash
cd $MODULE_DIR/test
bash test.qsub test.log
cat test.log    # all lines should read "Passed"
```

**Step 14 — Archive and clean up source**

```bash
cd $MODULE_DIR
tar czf _share_pkg8_<module_name>_<version>_src.tar.gz src
rm -rf src/*
```

This preserves the source archive in the package root while clearing src/ of unpacked files.

**Step 15 — Publish the module**

Create the symlink in the production module tree. Out-of-scope write — requires explicit
approval.

```bash
mkdir -p /share/module.8/<module8_category>/<module_name>
ln -s /share/pkg.8/<module_name>/<version>/modulefile.lua \
      /share/module.8/<module8_category>/<module_name>/<version>.lua
ls -la /share/module.8/<module8_category>/<module_name>/
```

Then run PkgAutoTest:

```bash
cd /projectnb/rcstest/yshen16/PkgAutoTest
bash test_module.sh <module_name> <version>
```

---

## Filling notes.txt from yaml fields

`newpkg` pre-seeds most of the header. Fill in the Building section body from the yaml.
Template (concrete — replace all placeholders):

```
=================================
 <module_name>
=================================

PACKAGE:   <module_name>
VERSION:   <version>
INSTALLER: <whoami output>
AI-ASSIST: Claude Code <cli-version> / <model-id>, scc-install-from-source
INSTALLED: <date MM/DD/YY>
UPDATED:   <date MM/DD/YY>


General notes for <module_name>:
=========================================================
Package URL: <url>


Prerequisites for building the package:
=========================================================
<prereqs, or "<none>">


Building and installing <module_name>:
=========================================================

MODULE_DIR="/share/pkg.8/<module_name>/<version>/"
INSTALL_DIR="/share/pkg.8/<module_name>/<version>/install"
SRC_DIR="/share/pkg.8/<module_name>/<version>/src"
BUILD_DIR="/share/pkg.8/<module_name>/<version>/build"

cd $MODULE_DIR/DIST
<fetch commands from source_url / tarball / extract_cmd fields>

cd $SRC_DIR/<source_dir>
<build commands>

mkdir -p $INSTALL_DIR/bin
cp <executable> $INSTALL_DIR/bin
cp LICENSE* $INSTALL_DIR

export PATH=$INSTALL_DIR/bin:$PATH
<verify_cmd>

# archive and remove src:
cd $MODULE_DIR
tar czf _share_pkg8_<module_name>_<version>_src.tar.gz src
rm -rf src/*


Post install instructions for <module_name>:
=========================================================

  Tests:
  ------
  cd $MODULE_DIR/test
  bash test.qsub test.log


  Package configuration:
  ----------------------


  Module file customization instructions:
  ----------------------------------------


  Usage:
  ------
  module load <module_name>/<version>

  echo $SCC_<UPPER_NAME>_DIR
  echo $SCC_<UPPER_NAME>_BIN

  <verify_cmd>

  module unload <module_name>/<version>
```

`AI-ASSIST:` line format and rules: `SKILL.md` step 9.

---

## Filling modulefile.lua from yaml fields

`newpkg` generates the skeleton. Customize using the `expose_*` fields:

```lua
help([[

<module_name> <version>: <short_description>

<longer description — write one paragraph>

For more information, please see <url>

The following environment variables are provided for convenience:
$SCC_<UPPER_NAME>_BASE -- Package Base Directory
$SCC_<UPPER_NAME>_DIR  -- Package Install Directory
$SCC_<UPPER_NAME>_BIN  -- Package Executables Directory   (if expose_bin: yes)
$SCC_<UPPER_NAME>_LIB  -- Package Libraries Directory     (if expose_lib: yes)
$SCC_<UPPER_NAME>_INCLUDE -- Package Headers Directory    (if expose_include: yes)
$SCC_<UPPER_NAME>_DATA    -- Package Data Directory       (if expose_data: yes)
$SCC_<UPPER_NAME>_EXAMPLES -- Package Examples Directory  (if expose_examples: yes)
$SCC_<UPPER_NAME>_LICENSE -- Package License Information  (if expose_license: yes)

]])

whatis("Name:         " .. myModuleName())
whatis("Version:      " .. myModuleVersion())
whatis("Categories:   <category>")
whatis("Keywords:     <keywords>")
whatis("URL:          <url>")
whatis("Description:  <short_description>")

local base = pathJoin("/share/pkg.8", myModuleName(), myModuleVersion())
setenv("SCC_<UPPER_NAME>_BASE", base)
base = pathJoin(base, "install")

setenv("SCC_<UPPER_NAME>_DIR",  base)

-- expose_bin: yes → uncomment; no → comment out
setenv("SCC_<UPPER_NAME>_BIN",     pathJoin(base, "bin"))
prepend_path("PATH",               pathJoin(base, "bin"))

-- expose_lib: yes → uncomment; no → leave commented
--setenv("SCC_<UPPER_NAME>_LIB",  pathJoin(base, "lib"))
--prepend_path("LD_LIBRARY_PATH", pathJoin(base, "lib"))
--prepend_path("PKG_CONFIG_PATH", pathJoin(base, "lib", "pkgconfig"))

-- expose_include: yes → uncomment; no → leave commented
--setenv("SCC_<UPPER_NAME>_INCLUDE", pathJoin(base, "include"))

-- expose_data: yes → uncomment; no → leave commented
--setenv("SCC_<UPPER_NAME>_DATA", pathJoin(base, "data"))

-- expose_examples: yes → uncomment; no → leave commented
--setenv("SCC_<UPPER_NAME>_EXAMPLES", pathJoin(base, "share", "examples"))

-- expose_license: yes → uncomment; no → leave commented
--setenv("SCC_<UPPER_NAME>_LICENSE", pathJoin(base, "LICENSE.txt"))

prepend_path("CMAKE_PREFIX_PATH", base)

-- extra_lib_paths: one prepend_path per entry
-- prepend_path("LD_LIBRARY_PATH", "/share/pkg.8/<dep>/<ver>/install/lib")
```

Rules:
- `<UPPER_NAME>` = `module_name` uppercased with hyphens → underscores
  (e.g. `aocl-blas` → `AOCL_BLAS`).
- Keep `SCC_<NAME>_BASE` and `SCC_<NAME>_DIR` active always.
- `expose_bin: yes` → activate both `setenv SCC_<NAME>_BIN` and `prepend_path PATH`.
- `expose_lib: yes` → activate `SCC_<NAME>_LIB`, `LD_LIBRARY_PATH`, and `PKG_CONFIG_PATH`.
- `expose_license: no` → leave `SCC_<NAME>_LICENSE` commented out.
- `extra_lib_paths` → one `prepend_path("LD_LIBRARY_PATH", ...)` per entry at the bottom.
- For `lib64` installs, replace `"lib"` with `"lib64"` throughout.
- Full lmod variable naming and a worked example: `.claude/references/lmod.md`.

---

## test.qsub structure

Shebang must be `#!/bin/bash -l`. First argument `$1` is the log file path.
`TOTAL_TESTS` drives the stderr messages.

Four-test pattern (adapt to what the package actually produces):

```bash
#!/bin/bash -l

LOG_FILE=$1
rm -f $LOG_FILE

TOTAL_TESTS=4

module purge
module --ignore-cache load <module_name>/<version>

EXP_DIR=./exp

# --- Test 1: binary runs (exit code) ---
<executable> --version &>>$LOG_FILE
if [ $? -eq 0 ]; then
   echo "Passed"
else
   echo "Error"
   >&2 echo "Executable failed to run, test #1 of $TOTAL_TESTS"
fi

# --- Test 2: version string matches expected ---
VERSION=$(<executable> --version 2>/dev/null)
if [ "$VERSION" = "<expected_version_string>" ]; then
   echo "Passed"
else
   echo "Error"
   >&2 echo "Version mismatch (got: $VERSION, expected: <expected>), test #2 of $TOTAL_TESTS"
fi

# --- Test 3: functional command runs (exit code) ---
<executable> <args> <input> -o <output> &>>$LOG_FILE
if [ $? -eq 0 ]; then
   echo "Passed"
else
   echo "Error"
   >&2 echo "Functional test failed, test #3 of $TOTAL_TESTS"
fi

# --- Test 4: output matches expected ---
# exclude volatile headers if any (e.g. grep -v "^@PG")
cmp --silent $EXP_DIR/<expected_output> <output>
if [ $? -eq 0 ]; then
   echo "Passed"
else
   echo "Error"
   >&2 echo "File content check failed, test #4 of $TOTAL_TESTS"
fi
```

Key rules:
- All software output goes to `$LOG_FILE` via `&>>` — **never** to stdout.
- Only `Passed` or `Error` goes to stdout. PkgAutoTest counts literal occurrences.
- Stderr messages (`>&2 echo "..."`) must include `test #N of $TOTAL_TESTS`.
- Test data lives in `test/`; expected outputs in `test/exp/`.
- Generate expected outputs before writing the script:
  ```bash
  cd $MODULE_DIR/test && mkdir -p exp
  <executable> <args> <input> > exp/<output> 2>/dev/null
  ```
- For tools needing a writable build dir, use `BUILD_DIR=$(mktemp -d)` and `rm -rf $BUILD_DIR` after.
- Exclude volatile output headers that embed version strings or command paths (e.g. `@PG` in SAM).
- If `reference_test_dir` is set, copy from there and update the module version line.

When `reference_test_dir` is set, copy instead:

```bash
cp -r <reference_test_dir>/* $MODULE_DIR/test/
# update the module load line: sed -i 's|<old_name>/<old_ver>|<module_name>/<version>|' test.qsub
```

Full PkgAutoTest rules and assertion helpers (compare_files.sh, shell_error.sh, etc.):
`references/testing-and-promotion.md`.

---

## Archive-and-clean step

After tests pass, before publishing:

```bash
cd $MODULE_DIR
tar czf _share_pkg8_<module_name>_<version>_src.tar.gz src
rm -rf src/*
```

The `.tar.gz` stays in the package root as the source record. `src/` is cleared of unpacked
files but the directory itself remains (do not delete it). For git clone installs there is
no DIST tarball, so the archive is the only source record — do not skip this step.

---

## test/ directory maintenance

After running tests, make the directory group-writable and remove build artifacts:

```bash
chmod -R g+w $MODULE_DIR/test
find $MODULE_DIR/test/ -maxdepth 1 \
  \( -name '*~' -o -name '*.e*' -o -name '*.o*' -o -name '.temp*' \) \
  ! -name 'test.log.exp' -print0 | xargs -0 rm -rf
```

Keep `test.log.exp` if present — it is a keeper file.

---

## Further reading

| Topic | Reference |
|---|---|
| newpkg prompts, categories, keyword rewriting, scripted feed | `references/newpkg.md` |
| notes.txt / modulefile.lua template structure and placeholders | `references/notes-and-modulefile-template.md` |
| Lmod variable naming, SCC_<PKG>_* conventions, prereq guard | `.claude/references/lmod.md` |
| PkgAutoTest harness, test.qsub rules, assertion helpers, promotion | `references/testing-and-promotion.md` |
| Install shapes (cmake, autotools, prebuilt, container, language runtime) | `references/install-styles.md`, `.claude/references/language-ecosystems.md` |
| test/ cleanup and investigating automated test failures | `references/rcs-conventions.md` |
