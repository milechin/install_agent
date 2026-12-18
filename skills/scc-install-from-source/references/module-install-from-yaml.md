# Module install driven by `module_input.yaml`

What this covers: when the user supplies a filled-in `module_input.yaml`, which field
feeds which step of the skill, so the agent can propose each step from the yaml instead
of re-asking. Template: `<skill-dir>/tools/module_input.yaml`. Driver: `<skill-dir>/tools/run_newpkg.sh`.

**This is a field mapping, not a second procedure.** The skill's nine steps and the
operating rules still govern every install started from a yaml: each step is proposed
and approved before it runs, writes stay inside the package dir, deletes are their own
approval-gated step, the build goes through `scc-build`, and every download's source is
approved. The yaml supplies the *values*; it does not pre-approve anything.

Paths below use `<PKG_ROOT>` for `/share/pkg.8` (production) or `$SANDBOX/pkg.8`
(practice mode — see the skill's Practice section).

---

## Field reference

| Field | Drives |
|---|---|
| `module_name` | newpkg prompt 1; `SCC_<UPPER_NAME>_*` prefix; notes.txt header; publish path |
| `version` | newpkg prompt 2; directory paths throughout |
| `category` | newpkg prompt 3. `rcstools` and `test` are not in newpkg's 12-item list — `run_newpkg.sh` scaffolds with `utilities` and patches `whatis("Categories:")` back (`references/newpkg.md`, `references/rcs-conventions.md`) |
| `short_description` | newpkg prompt 4; `whatis("Description: ...")` and the `help()` block |
| `prereqs` | newpkg prompt 5; prereq guard in `modulefile.lua`; Prerequisites section of notes.txt |
| `url` | newpkg prompt 6; `whatis("URL: ...")`; notes.txt Package URL |
| `keywords` | newpkg prompt 7; `whatis("Keywords: ...")`. **Must already start `alma8, <category>`** — a piped value replaces newpkg's default, which is what would have added them (`references/newpkg.md`) |
| `source_url` | Step 4 fetch. `"https://... (git clone, tag vX.Y.Z)"` means clone, not download |
| `tarball` | Filename downloaded into `DIST/`. `"n/a"` for git clone |
| `source_dir` | Directory the extract creates inside `src/`. `"n/a"` for git clone or a flat archive |
| `extract_cmd` | `tar` flags, e.g. `xjf`. `"n/a"` for git clone |
| `configure_flags` | Extra `./configure` flags, never `--prefix`. `"n/a"` if not autotools |
| `extra_lib_paths` | Extra `LD_LIBRARY_PATH` entries in the modulefile (space-separated) |
| `extra_share_dirs` | Source subdirectories to copy into `install/share/` |
| `verify_cmd` | Post-install check, e.g. `minimap2 --version` |
| `expose_bin` / `_lib` / `_include` / `_data` / `_examples` / `_license` | `yes` activates the matching `SCC_<NAME>_*` line (and `PATH` / `LD_LIBRARY_PATH` for bin / lib); `no` leaves it commented |
| `reference_test_dir` | If set, start `test/` from a prior install's tests instead of writing from scratch |
| `module8_category` | `/share/module.8/<category>/` directory for the publish symlink. Differs from `category` for `rcstools` / `test` |

`<UPPER_NAME>` is `module_name` upper-cased with hyphens turned to underscores
(`aocl-blas` → `AOCL_BLAS`); the wiki's page on the module tree has the naming convention (`<plugin-root>/references/wiki.md`).

---

## Where each field is used, by skill step

| Skill step | Yaml fields | Notes |
|---|---|---|
| 1 Research | all | Read the yaml first; research only what it leaves empty or doubtful. Its values are a starting point, not verified facts — a wrong `source_url` is still a wrong source. |
| 2 Scaffold | `module_name` `version` `category` `short_description` `prereqs` `url` `keywords` | `bash run_newpkg.sh /absolute/path/to/module_input.yaml`, with `PKG_ROOT` set for practice mode. Absolute path required. Propose it like any step. |
| 3 Prerequisites | `prereqs` | Record the exact `module load` lines in notes.txt. Empty means skip. |
| 4 Download & unpack | `source_url` `tarball` `source_dir` `extract_cmd` | See *Fetching* below. State the source and where it came from for approval (operating rule 6). |
| 5 Build | `configure_flags` `extra_share_dirs` `verify_cmd` | Hand `scc-build` the commands. Autotools: `./configure <configure_flags> --prefix=<install>`, then `make -j$NSLOTS`, `make install`. Other shapes: `references/install-styles.md`. |
| 6 Permissions | — | Same as the skill; the yaml adds nothing. |
| 7 Modulefile | `short_description` `url` `keywords` `expose_*` `extra_lib_paths` | See *Modulefile* below. |
| 8 Test | `verify_cmd` `reference_test_dir` | See *Test* below. |
| 9 Finalize & promote | `module8_category` | Publishing is a write outside the package dir: propose the exact paths and wait. |

### Fetching

- **Tarball:** download into `DIST/`, extract into `src/`. If `source_dir` is not `n/a`,
  the source lands in `src/<source_dir>`.
- **Git clone:** clone into `src/`, then check out the tag. Before cloning, confirm the
  tag exists on the remote:

  ```bash
  git ls-remote --tags <repo_url> | grep <tag>
  ```

  If it is missing, stop — the repo owner must create and push it before the install can
  proceed. A clone leaves nothing in `DIST/`; say so in notes.txt, because the source
  record is then only the repo URL and tag.

### Modulefile

`newpkg` generates the skeleton, including `base` built from `myModuleName()` /
`myModuleVersion()` and the `$PWD` it ran in — do not replace it with a hardcoded
`/share/pkg.8` path, which breaks practice mode. Use the yaml to decide what to
uncomment:

- `SCC_<NAME>_BASE` and `SCC_<NAME>_DIR` stay active always.
- `expose_bin: yes` → `SCC_<NAME>_BIN` and `prepend_path("PATH", ...)`.
- `expose_lib: yes` → `SCC_<NAME>_LIB`, `LD_LIBRARY_PATH`, and `PKG_CONFIG_PATH`. For a
  `lib64` install, use `lib64` throughout.
- `expose_include` / `_data` / `_examples` / `_license` → the matching `SCC_<NAME>_*` line.
- `extra_lib_paths` → one `prepend_path("LD_LIBRARY_PATH", ...)` per entry.
- `help()` text: `short_description`, one paragraph of long description, `url`, and the
  variable list matching what is active.

Template fields and their sources: `references/notes-and-modulefile-template.md`.

### notes.txt

`newpkg` pre-seeds the header. Fill the Building section with the commands that were
actually run and approved, in order, from `cd <PKG_ROOT>/<name>/<version>/DIST` through
`verify_cmd`, so another staffer can reproduce the install from the file alone. The
`AI-ASSIST:` line and its rules are in `SKILL.md` step 9.

### Test

- If `reference_test_dir` is set, copy its contents into `test/` and update the
  `module load` line to the new `<name>/<version>`; otherwise write `test.qsub` from
  scratch.
- `verify_cmd` is a good test 1 (binary runs, exit code). Remaining tests and the
  `Passed` / `Error` stdout rule: the wiki's test-writing guide.
---

## Further reading

| Topic | Reference |
|---|---|
| newpkg prompts, categories, keyword rewriting, scripted feed | `references/newpkg.md` |
| notes.txt / modulefile.lua template fields and placeholders | `references/notes-and-modulefile-template.md` |
| Lmod variable naming, `SCC_<PKG>_*`, prereq guard | the wiki's module-tree page (via `<plugin-root>/references/wiki.md`) |
| test.qsub rules, helpers, promotion | the wiki's test-writing guide and basic install steps; harness internals in `references/testing-and-promotion.md` |
| Install shapes (cmake, autotools, prebuilt, container, language runtime) | `references/install-styles.md`, `<plugin-root>/references/language-ecosystems.md` |
| `test/` cleanup and investigating automated test failures (removals are deletes: own approved step) | `references/rcs-conventions.md` |
