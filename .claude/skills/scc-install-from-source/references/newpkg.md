# newpkg

What this covers: what the `newpkg` scaffolding tool is, how it behaves, and exactly
what it generates. Everything here is read from the installed
`$SCC_NEWPKG_DIR/newpkg` and its templates.

Upstream: <https://github.com/bu-rcs/newpkg>. Several versions are installed under
`/share/pkg.8/newpkg`; the module selects one and `$SCC_NEWPKG_DIR` points at it.

## It is not on PATH until loaded

```bash
module load newpkg      # from /share/module.8/utilities
```

Without this, `newpkg: command not found` — the module is in `utilities`, which *is* on
the default `MODULEPATH`, but the tool itself is not in any default `PATH` entry.

`newpkg` takes **no arguments and has no `--help`**. Its `main` calls
`check_sharepkg`, `packageinfo_set`, `create_structure`, `create_notesfile`,
`create_modulefile`, `create_test`, then exits.

## Where it must run

`check_sharepkg()` reads `/usr/local/etc/distro`, maps the OS tag to a package root
(`alma8` → `/share/pkg.8`), and compares it to `$PWD`. If they differ:

```
Warning: We are not in /share/pkg.8. Continue? <y/N>
```

Anything other than `y`/`yes` exits. Answering `y` proceeds and is what practice/sandbox
mode does — but note **the generated `notes.txt` and `modulefile.lua` bake in `$PWD`**
(`local base = pathJoin("$PWD",myModuleName(),myModuleVersion())`), so the paths in the
generated files follow wherever you ran it.

Prior-install metadata is looked up under the OS's package root, falling back to the
previous generation's root (`/share/pkg.8` then `/share/pkg.7`) — so it still *reads*
`/share/pkg.8/<pkg>` even when run from a sandbox. That read is harmless.

## Prompts, in order

`packageinfo_set` calls the getters in this sequence:

| # | Prompt | Behavior |
|---|---|---|
| 1 | `Package Name:` | Then looks for prior installs to pre-fill later fields |
| 2 | `Package Version:` | Rejects empty; rejects `$PWD/<name>/<version>` already existing; re-prompts |
| 3 | `Package Category:` | Pre-filled from the prior install's `whatis` Categories; lowercased; must be in the 12-item list or it re-prompts |
| 4 | `Package Short Desc:` | Pre-filled from prior install |
| 5 | `Package Prereqs:` | Space/comma list of `mod/ver`. Drives the generated prereq guard |
| 6 | `Package URL:` | Pre-filled from prior install; format-checked |
| 7 | `Package Keywords:` | Pre-filled; see the rewriting below |

Accepted categories (`category_array` in the script):

```
programming  libraries  statistics  math-eng  bioinformatics  chemistry
gis  imaging  visualization  utilities  hadoop  machine-learning
```

Note this is **12 items — `rcstools` and `test` are valid `/share/module.8` directories
but are not selectable categories.**

Pre-fill comes from the most recently modified `modulefile.*` under
`<root>/<package_name>` (max depth 2), parsed for `whatis` Categories / Description /
URL / Keywords. Both `.lua` and legacy `.tcl` modulefiles are handled.

### Keyword rewriting

`get_keywords()` does not simply accept your input. It strips any OS tag
(`alma8`/`centos7`/`centos6`) and the chosen category from the list, then re-prepends
them in fixed order:

```
<os-tag>, <category>, <your remaining keywords>
```

so `alma8` is the first keyword and the category the second — **when the prompt is
answered interactively and the default accepted or edited.** That list is only the `-i`
default of the prompt; a piped line replaces it (see the scripted-feed gotchas
below). The whole string is lowercased. This is the origin of the `alma8` keyword
seen throughout `/share/module.8`.

`newpkg` is **interactive** (`read -e -p`, with `-i` defaults). A non-interactive feed
works only if every value is already valid, because invalid category/version re-prompt
and would consume the next piped line:

```bash
printf '%s\n' <name> <version> <category> <desc> <prereqs> <url> <keywords> | newpkg
```

Piped values also overwrite the pre-filled description/URL/keywords rather than editing
them.

## What it creates

`create_structure()`:

```bash
mkdir -m 775 "<pkg>"                  # only if absent
# if the user is in the apps group:
chgrp apps "<pkg>"; chmod g+s "<pkg>"   # -> rwxrwsr-x, so other apps members can add versions
mkdir <pkg>/<version>{,/DIST,/build,/install,/src,/test}
```

### What each directory is for

The five directories are a contract, not scratch space. Keeping them separate is what
makes an install auditable a year later — what was downloaded, what it was built from,
what the build produced, and what users actually get:

| Directory | Holds | Never |
|---|---|---|
| `DIST/` | the **pristine downloaded archive**, exactly as fetched | edited or deleted — it is the evidence of what was installed |
| `src/` | the **unpacked source tree** | build output, if it can be avoided |
| `build/` | **build artifacts and build logs** — the out-of-tree build directory | anything users need at runtime |
| `install/` | the **finished application only** — what `$SCC_<PKG>_DIR` exposes | object files, build logs, or intermediate output |
| `test/` | `test.qsub`, the `doc` symlink, and test inputs | output written at test time (see [testing-and-promotion.md](testing-and-promotion.md) rule 5) |

`template_notes.txt` names the first four as variables — `MODULE_DIR`, `INSTALL_DIR`,
`SRC_DIR`, `BUILD_DIR` — so the separation is built into the recipe you are expected to
write.

**`build/` is empty in most packages (108 of 560 are non-empty), and that is not a
violation.** A prebuilt tarball, a container, and a conda environment have no build step
at all — nothing legitimately goes there. The rule is about where build products go
*when there are any*.

⚠️ **Some packages must be built inside `src/`** because their build system bakes
absolute paths, or refuses an out-of-tree build. That is an accepted exception, not a
failure — in the corpus, `src/` holds 30 log files against `build/`'s 41, so it is
common. When you take that route, **say so in `notes.txt`** with the reason, so the
next installer does not "fix" it back.

Then:

| Function | Output | From template |
|---|---|---|
| `create_notesfile` | `<pkg>/<version>/notes.txt` | `templates/template_notes.txt` |
| `create_modulefile` | `<pkg>/<version>/modulefile.lua` | `templates/template_modulefile.lua` |
| `create_test` | `test/test.qsub` | `templates/template_test.qsub` |
| `create_test` | `test/doc` → **symlink** to newpkg's own `install/doc/` | — |

Both files are produced by `eval "cat << EOF"` over the template, so every `$var` and
`$(date +%D)` in the template is expanded at generation time.

The four shipped templates:

| Template | Becomes |
|---|---|
| `template_notes.txt` | `notes.txt` — see [notes-and-modulefile-template.md](notes-and-modulefile-template.md) |
| `template_modulefile.lua` | `modulefile.lua` — see [lmod.md](../../../references/lmod.md) |
| `template_prereqblock.txt` | Interpolated *into* the modulefile as the prereq guard |
| `template_test.qsub` | `test/test.qsub` — see [testing-and-promotion.md](testing-and-promotion.md) |

The `test/doc` symlink exposes newpkg's helper test scripts:
`compare_dirs.sh`, `compare_files.sh`, `do_files_exist.sh`, `file_type.sh`,
`min_file_size.sh`, `open_virtual_gui.sh`, `shell_error.sh`, `string_in_file.sh`, plus
`readme.bin`, `readme.gui`, `readme.lib`, `readme_test.txt`.

Note it creates **only** `modulefile.lua` — the in-script comment showing a
`modulefile.tcl` is stale.

## The generated prereq guard

`generate_friendlyprereq_lua()` turns the prereq list into four pieces, then fills
`template_prereqblock.txt`:

1. chained `if not isloaded("mod/ver") or not isloaded(...)`
2. a one-line list for the OnDemand message, `<prereqs> <pkg>/<version>`
3. a multi-line `module load ...` list for the non-OnDemand error message
4. real `prereq("mod/ver")` lines

So declaring prereqs at scaffold time produces both a friendly load-order error and
enforced `prereq()` calls. Declaring none leaves the block empty.

`installer_name` is filled from `whoami`.

## Scripted (non-interactive) newpkg via `module_input.yaml`

The plain `printf | newpkg` pipe works but is fragile: an invalid category or
duplicate version causes a re-prompt, which consumes the next piped line and
silently misaligns every subsequent answer. A more robust pattern uses a
structured YAML file and a driver script that validates inputs before feeding
them:

**`module_input.yaml`** (template at `tools/module_input.yaml` — copy and fill one per install):

```yaml
module_name:       "samtools"
version:           "1.23"
category:          "bioinformatics"
short_description: "Tools for manipulating next-generation sequencing data"
prereqs:           ""
url:               "https://www.htslib.org/"
keywords:          "alma8, bioinformatics, samtools, sequencing, bam, sam"
```

**`run_newpkg.sh`** is the driver, at `tools/run_newpkg.sh`. Read it rather than a
copy here — a pasted listing goes stale. It reads the yaml, feeds `newpkg` the seven
answers in prompt order, and handles the cases below.

**Known gotchas:**

1. **Pass an absolute path.** The script `cd`s to the package root before calling
   `parse`, so a relative yaml path resolves against that root and fails:
   ```bash
   bash run_newpkg.sh /absolute/path/to/module_input.yaml
   ```

2. **Keywords are not rewritten on a piped run.** `get_keywords` builds
   `<os-tag>, <category>, ...` only as the `-i` *default* shown at the prompt; a piped
   line replaces it (`newpkg` line 247). So the yaml `keywords` must itself start with
   `alma8, <category>`, or the generated `whatis("Keywords: ...")` lacks them.
   `run_newpkg.sh` warns if `alma8` is missing.

3. **Outside `/share/pkg.8`, `newpkg` asks a prompt first.** `check_sharepkg` runs
   before the name prompt and reads `Continue? <y/N>` whenever `$PWD` is not the real
   `/share/pkg.8`. A piped feed without a leading `y` loses its first answer to that
   prompt and every later one shifts. Set `PKG_ROOT=$SANDBOX/pkg.8` for a practice run;
   the script then feeds the `y` itself. (`PKG_ROOT` defaults to `/share/pkg.8`.)

4. **`rcstools` is not an accepted category.** The 12-item category list does not
   include `rcstools` or `test`. The script scaffolds with `utilities` and patches
   `whatis("Categories: ...")` back to the real value in `modulefile.lua`. See also:
   `rcs-conventions.md`.

Verify the piped feed succeeded by confirming the directory was created:

```bash
ls $PKG_ROOT/<pkg>/<version>/   # DIST build install src test notes.txt modulefile.lua
```

## Ask the tool

`newpkg` has **no `--help` and takes no arguments** — verified. Nothing about its behaviour
is obtainable from the tool itself, which is why this file transcribes it. The nearest
substitutes:

| Question | Command |
|---|---|
| Where is the installed copy? | `module load newpkg; echo $SCC_NEWPKG_DIR` |
| What does it actually do? | `awk '/^<function>/,/^}/' $SCC_NEWPKG_DIR/newpkg` — see the verify block |
| What does it generate? | `ls $SCC_NEWPKG_DIR/templates/` |
| What changed between versions? | `$SCC_NEWPKG_DIR/CHANGELOG.md` |

## Verify these facts

`$SCC_NEWPKG_DIR` is set by the module and points at the **installed version's** `install/`
directory — use it instead of a version-pinned path, so these keep working after an upgrade.
Each function is located by name rather than by line number for the same reason.

```bash
module load newpkg && command -v newpkg && echo "$SCC_NEWPKG_DIR"
ls $SCC_NEWPKG_DIR/templates/    # the four templates
ls $SCC_NEWPKG_DIR/doc/          # helper test scripts

N=$SCC_NEWPKG_DIR/newpkg
awk '/^check_sharepkg/,/^}/'   $N     # OS -> package-root mapping, the $PWD warning
awk '/^get_category/,/^}/'     $N     # the accepted category list
awk '/^get_keywords/,/^}/'     $N     # OS/category keyword rewriting
awk '/^create_structure/,/^}/' $N     # the directory tree, mode 775, apps setgid
awk '/^create_test/,/^}/'      $N     # test.qsub copy + doc symlink
grep -n 'PACKAGE_NAME=' $N            # uppercase, hyphens -> underscores
```

If a function has been renamed upstream, `grep -n '^[a-z_]* ()' $N` lists them all.

## Further reading

| Source | Covers |
|---|---|
| `$SCC_NEWPKG_DIR/README.md` and `CHANGELOG.md` | The installed copy's own docs — **the reliable source**, always readable |
| <https://github.com/bu-rcs/newpkg> | Upstream repo, cited by the script's own header. ⚠️ **404 anonymously** — private or renamed; needs BU org access |
| <https://github.com/bu-rcs/software_installation/wiki> | RCS software-installation wiki. ⚠️ **404 anonymously** — same caveat |
| <https://www.bu.edu/tech/support/research/software-and-programming/software-and-applications/request-software/> | The user-facing request process that precedes an install |

⚠️ The two GitHub links above return 404 without authentication (checked). Prefer the
installed copy under `/share/pkg.8/newpkg/` — it is the actual version in use anyway. If
you need the upstream and cannot reach it, say so rather than guessing at its contents.
