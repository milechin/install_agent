# The notes.txt and modulefile.lua templates

What this covers: the **structure** of the two files `newpkg` generates — every section,
every placeholder, and what fills it. Transcribed from
`$SCC_NEWPKG_DIR/templates/`. How to *write* the content is a
practice, in [rcs-conventions.md](rcs-conventions.md).

## notes.txt

`template_notes.txt` is expanded through
`eval "cat << NOTESFILE"`, so `$vars` and `$(date +%D)` resolve at scaffold time.

```
=================================
 $package_name
=================================

PACKAGE:   $package_name
VERSION:   $package_version
INSTALLER: $installer_name
INSTALLED: $(date +%D)
UPDATED:   $(date +%D)


General notes for $package_name:
=========================================================
Package URL: $package_url


Prerequisites for building the package:
=========================================================
$package_prereqs

# If this is Singularity container install see:
# https://github.com/bu-rcs/software_installation/wiki/Installing-a-module-inside-of-a-Singularity-container


Building and installing $package_name:
=========================================================

MODULE_DIR="$PWD/$package_name/$package_version/"
INSTALL_DIR="$PWD/$package_name/$package_version/install"
SRC_DIR="$PWD/$package_name/$package_version/src"
BUILD_DIR="$PWD/$package_name/$package_version/build"


cd DIST;
# Download source from $package_url


Post install instructions for $package_name:
=========================================================

  Tests:
  ------


  Package configuration:
  ----------------------


  Module file customization instructions:
  ---------------------------------------
```

### Sections and who fills them

| Section | Filled by | Notes |
|---|---|---|
| Header block | `newpkg` | `INSTALLER` from `whoami` (a BU username); `INSTALLED`/`UPDATED` from `date +%D`, i.e. `MM/DD/YY` |
| `AI-ASSIST:` header line | the agent | **Not a `newpkg` field** — added by hand under `INSTALLER:` when an AI agent edited the file. `INSTALLER:` stays the human who approved the install. Format and rules: `SKILL.md`. Zero occurrences in the corpus as of 2026-08 — this is a new convention, not established practice |
| `General notes` / `Package URL` | `newpkg` prompt 6 | |
| `Prerequisites for building` | `newpkg` prompt 5, then the installer | Where the real `module load` lines go |
| Singularity comment | `newpkg` (boilerplate) | Emitted unconditionally by the template, container or not. Installers often delete it: 342 of 546 finished `notes.txt` still carry it — see the false-positive note below |
| `Building and installing` | the installer | Pre-seeded with the four path variables and a `cd DIST;` stub |
| `Post install > Tests` | the installer | |
| `Post install > Package configuration` | the installer | |
| `Post install > Module file customization instructions` | the installer | Used to record the intended `setenv`/`prepend_path` block — filled in about a third of the time (177 of 546) |

### The four-variable idiom

The template declares these before any build commands, and the corpus uses them
throughout:

```bash
MODULE_DIR="/share/pkg.8/<pkg>/<version>/"     # note the trailing slash
INSTALL_DIR="/share/pkg.8/<pkg>/<version>/install"
SRC_DIR="/share/pkg.8/<pkg>/<version>/src"
BUILD_DIR="/share/pkg.8/<pkg>/<version>/build"
```

`$PWD` is expanded at scaffold time, so these are absolute literal paths in the
generated file, reflecting wherever `newpkg` ran. `DIST` gets no variable — the template
uses a bare `cd DIST;`. Some packages add `DIST_DIR` or `DOWNLOAD_DIR` themselves.

### ⚠️ The Singularity boilerplate is not a signal

The template emits the comment unconditionally, so a naive `grep -li singularity` matches
**364** files while only **46** contain an actual singularity command — an overstatement of
roughly **8×**. Any question about container usage must match on a verb
(`singularity build|pull|exec|run|shell`) or on `scc-singularity`; see
[finding-prior-installs.md](finding-prior-installs.md).

Two details that complicate the naive count in both directions: **342** files carry the
boilerplate (installers delete it from the rest, in every year sampled), and of the 46 real
container installs only **30** kept it — so the boilerplate is neither universal nor a
reliable marker of anything.

### Corpus shape

Several hundred `notes.txt` files under `/share/pkg.8`, written by a dozen-odd installers
over several years, at a steady pace of roughly 150 per year. That drift matters when
reading them: **an older file's style is not necessarily current practice.** For the live
distribution by year or installer, see the recipes in
[finding-prior-installs.md](finding-prior-installs.md).

## modulefile.lua

`template_modulefile.lua` placeholders, in order of appearance:

| Placeholder | Source |
|---|---|
| `$package_name`, `$package_version` | prompts 1–2 |
| `$package_desc` | prompt 4 (used in both `help` and `whatis Description`) |
| `$package_url` | prompt 6 |
| `<<Place Long Description of Package Here>>` | **literal text left for the installer to replace** |
| `${PACKAGE_NAME}` | `$package_name` uppercased, `-` → `_` |
| `$package_category` | prompt 3 |
| `$package_keywords` | prompt 7, after OS/category rewriting |
| `$prereq_friendly_text_lua` | the whole prereq guard, built from `template_prereqblock.txt` |
| `$PWD` | the directory `newpkg` ran in |

Structural facts:

- `help([[ ... ]])` lists all eight `SCC_<PKG>_*` variables as documentation, escaped
  `\$` so they appear literally.
- Six `whatis` lines: `Name`, `Version`, `Categories`, `Keywords`, `URL`, `Description`.
  A comment in the template states categories and keywords must be lowercase.
- `local base = pathJoin("$PWD", myModuleName(), myModuleVersion())` →
  `setenv SCC_<PKG>_BASE` → then `base = pathJoin(base,"install")`, so everything after
  is relative to the install prefix.
- **Active by default:** `SCC_<PKG>_BASE`, `_DIR`, `_BIN`;
  `prepend_path("PATH", <install>/bin)`; `prepend_path("CMAKE_PREFIX_PATH", <install>)`.
- **Commented out, for the installer to enable as applicable:** `_LIB`, `_INCLUDE`,
  `_DATA`, `_EXAMPLES`, `_LICENSE`; `prepend_path` for `LD_LIBRARY_PATH` and
  `PKG_CONFIG_PATH`.
- `SCC_<PKG>_LICENSE` defaults to `pathJoin(base,"license")` — a path that **almost never
  exists**: only 5 of 549 installs have an `install/license`. The installer is expected to
  place the license file and repoint the variable.

Variable naming and the `SCC_<PKG>_*` table: the wiki page `Lmod-and-the-SCC-Module-Tree` ([wiki.md](../../../references/wiki.md)).

## template_prereqblock.txt

Interpolated into the modulefile wherever `$prereq_friendly_text_lua` appears. On `load`
it checks `isloaded()` for each prereq and, if any is missing, emits one of two messages
before `LmodError()`:

- On `scc-ondemand1` / `scc-ondemand2`: a message giving the modules **in required load
  order**, because OnDemand sessions need that ordering to start.
- Elsewhere: a bordered `ERROR:` block listing `module load <mod>` lines.

It ends with real `prereq("mod/ver")` lines. With no prereqs declared, the block is empty.

**The OnDemand check is a literal hostname comparison** (`host == "scc-ondemand1" or host
== "scc-ondemand2"`). Lmod on the SCC also provides an `is_ondemand()` site function that
covers `scc-test-pub` as well — see [lmod.md](../../../references/lmod.md).

## Ask the tool

The templates are files, so read them rather than trusting any transcription here:

| Question | Command |
|---|---|
| What does the template actually contain? | `cat $SCC_NEWPKG_DIR/templates/template_notes.txt` |
| What placeholders does the modulefile use? | `cat $SCC_NEWPKG_DIR/templates/template_modulefile.lua` |
| What does a real, finished example look like? | `cat /share/pkg.8/palm/25.10/notes.txt` |
| Modulefile function reference | <https://lmod.readthedocs.io/en/latest/050_lua_modulefiles.html> |

This file documents what those don't say: which fields `newpkg` fills versus the installer,
that the Singularity comment is unconditional boilerplate, and that `find_qsub.py` parses
`INSTALLER:` and `INSTALLED:` out of the header.

## Verify these facts

```bash
cat $SCC_NEWPKG_DIR/templates/template_notes.txt
cat $SCC_NEWPKG_DIR/templates/template_modulefile.lua
cat $SCC_NEWPKG_DIR/templates/template_prereqblock.txt
ls /share/pkg.8/*/*/notes.txt | wc -l
grep -hI '^INSTALLED:' /share/pkg.8/*/*/notes.txt | grep -oE '[0-9]{2}$' | sort | uniq -c
grep -lIi singularity /share/pkg.8/*/*/notes.txt | wc -l
grep -lIi -e 'singularity build' -e 'singularity pull' -e 'singularity exec' \
          -e 'singularity run' -e 'singularity shell' -e 'scc-singularity' \
          /share/pkg.8/*/*/notes.txt | wc -l
```

## Further reading

| Source | Covers |
|---|---|
| `$SCC_NEWPKG_DIR/templates/` | The authoritative templates — always readable |
| <https://github.com/bu-rcs/newpkg> | Upstream repo. ⚠️ **404 anonymously**; use the installed copy above |
| <https://github.com/bu-rcs/software_installation/wiki> | Source of the URL in the boilerplate block. ⚠️ **404 anonymously** — needs BU org access |
| <https://lmod.readthedocs.io/> | Modulefile functions used by `template_modulefile.lua` |
