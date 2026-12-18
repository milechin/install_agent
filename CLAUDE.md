# install_agent

Claude Code **skills and sub-agents** for installing software on the BU
Shared Computing Cluster (SCC). Audience: RCS staff. This repo is not an
application — it is a collection of agent definitions that drive software
installs on the SCC.

## Layout

| Path | What it is |
|------|-----------|
| `.claude-plugin/plugin.json` | The plugin manifest. The repo root **is** the plugin (`install-agent`): `skills/`, `agents/`, `references/` and `scripts/` sit at the root, and Claude loads it with `--plugin-dir`. |
| `skills/scc-install-from-source/SKILL.md` | The install playbook (9 steps: research → `newpkg` scaffold → prereqs → download → build → permissions → modulefile → test → promote). |
| `references/` | **Ten general SCC references** — `wiki.md` (how to read the wiki and use its generated index), environment, Lmod, SGE, job failures, build failures, GPU/CUDA, MPI/OpenMP, containers, language ecosystems. Task-neutral facts usable by any skill. Where the wiki documents a procedure, the reference points to it instead of repeating it. |
| `skills/scc-install-from-source/references/` | **Eight install-process references** — `newpkg`, notes/modulefile templates, install styles, testing/promotion, finding prior installs, `upstream-recipes.md` (deriving dependencies from Spack/conda-forge/bioconda), `module-install-from-yaml.md` (which `module_input.yaml` field feeds which skill step — a mapping, not a second procedure), and `rcs-conventions.md` (staff practice, labeled as convention). |
| `skills/scc-install-from-source/tools/` | `run_newpkg.sh` + `module_input.yaml`: a scripted `newpkg` feed that handles the `rcstools` category and, with `PKG_ROOT=$SANDBOX/pkg.8`, practice mode (it answers `newpkg`'s "not in /share/pkg.8" prompt itself). |
| `scripts/wiki-sync.sh` | `info` / `status` / `update` / `index` for a local clone of the bu-rcs/software_installation **wiki** (`$WIKI_DIR`, default `./wiki` in the working directory). `status` exits 1 when the clone is behind the remote. The wiki is the **single copy of the install procedures**; the references hold only what the wiki does not say and send the reader to it for the rest, **without naming pages or sections**. `index` writes `$WIKI_DIR/.wiki-index.md` (generated, inside the clone and excluded from its `git status`, never in the plugin directory so a shared read-only install works): every page's title and headings with anchors, rebuilt by `update`. That index is how the agent finds a page, so a renamed wiki page cannot leave a stale pointer. `SKILL.md` stops if the clone is missing. When the wiki and a reference disagree, fix whichever is wrong against the cluster. The wiki is **private**: needs a read-only token in `~/.config/install_agent/wiki-token`; network git ignores stored logins/`~/.netrc`. `update --as-me` (interactive terminal only, run by a human) uses the human's own git login instead. Never pushes. |
| `scripts/check-references.sh` | Read-only validation that the references are **accurate** — about 165 assertions (about 175 with `--net`). Run after editing a reference. |
| `tests/` | Framework testing whether the references are **sufficient**: runs the agent against a real install inside a `bwrap` jail (`/share` read-only, target version blinded) and scores the tangents it took. See `tests/README.md`. |
| `agents/scc-build.md` | Sub-agent that executes the approved compile inside the interactive job and reports back. |
| `sandbox/` | A convenient disposable practice tree (gitignored). Practice mode actually prompts for any sandbox path; this one is just a handy default for in-repo testing. |


> **Related repo:** the Singularity-based agent sandbox that was prototyped here now
> lives at <https://github.com/milechin/scc-agent-sandbox>. It jails an agent in a
> container with one package version blinded, and is agent-agnostic — the harness in
> `tests/` (bwrap-based, specific to this skill) is the one that stayed.

## Environment facts (the SCC)

> Condensed. Full detail, with verification commands, lives in
> `references/` (general SCC facts) and the skill's own `references/`
> (the install process).

- **AlmaLinux 8.10** (`/usr/local/etc/distro` → `alma8`). The `.7`/`.8`/`.9`
  suffixes on the `/share` trees track the OS major version.
- **Software installs into `/share/pkg.8/<pkg>/<version>/`** and is exposed to
  users via Lmod modulefiles symlinked under `/share/module.8/`.
- **`newpkg`** (`module load newpkg`) is the canonical scaffolding tool — it
  creates the dir structure and templated `notes.txt` / `modulefile.lua`. Never
  hand-create the layout. Source: github.com/bu-rcs/newpkg.
- **Builds run only inside an interactive job on a compute node** (`$NSLOTS`
  set), never on login nodes. The user starts the job and launches Claude in it.
- **No root.** No `sudo`, and OS package managers (`dnf`/`yum`/`apt`) do not
  work. Dependencies come from `module load` or are built from source.
- The reference worked example is `/share/pkg.8/palm/25.10/` (`notes.txt` =
  recipe, `modulefile.lua` = conventions).

## Operating rules (apply to every install)

1. **Approve every step** — propose exact commands/files and wait for approval
   before running each step. Never run the workflow autonomously.
2. **Write scope** — write only inside the `newpkg` package dir
   (`/share/pkg.8/<pkg>/<version>/`); anything outside (notably the
   `/share/module.8` symlinks) needs explicit per-path approval.
3. **No privileged installs** — no `sudo`, no OS package managers.
4. **Deletes always need approval** — any directory wipe (limited to `build/`
   and `install/` contents; never `DIST/` or `src/`) is its own approval-gated
   step naming the exact path.

These rules live in full in the skill; keep the skill and this file in sync if
they change.

## Running an install

1. From a login node: `qrsh -P <project> -pe omp <cores>` (sets `$NSLOTS`).
2. Run `claude --plugin-dir /projectnb/dvm-rcs/projects/git/install_agent` from any directory.
3. Trigger `/install-agent:scc-install-from-source`. For a **practice run**, say so — the skill
   will ask for a sandbox directory (the repo's `sandbox/` is a fine choice) and
   use it instead of `/share` (see the skill's Practice mode).

## Adding / tuning skills and agents

- Skills: `skills/<name>/SKILL.md` with `name` + `description`
  frontmatter. Agents: `agents/<name>.md`. Both are namespaced by the plugin name.
- **Paths in skill/agent text** use `${CLAUDE_PLUGIN_ROOT}` and `${CLAUDE_SKILL_DIR}`; Claude
  Code substitutes them in `SKILL.md` and agent bodies but **not** in files read with `Read`
  and **not** in the Bash environment. So `SKILL.md` states the resolved paths, and the
  reference files write `<plugin-root>` / `<skill-dir>`. Never hard-code a repo path.
- **References state facts, not preferences.** A new claim in
  `references/*.md` must be checkable by a command that file lists; anything
  attested only by a single installer's `notes.txt` comment does not belong
  there — teach the search instead (`finding-prior-installs.md`). Practices go
  in `rcs-conventions.md`; binding rules go in `SKILL.md`.
- **Cite specific installs freely — except a current test case.** Worked examples are
  the evidence behind a claim, so `palm/25.10`, `root/6.32.06` and the rest stay named.
  But a reference naming a package/version listed in `tests/cases/*.env` hands the agent
  the answer the jail is blinding, and the run then measures reading comprehension
  instead of reference quality. For those, teach the search rather than naming the
  install. `check-references.sh` enforces this across every case file — an `anvio/9`
  citation, including a runnable `grep` of its `notes.txt`, survived two scored anvio
  runs before that check existed.
- **Don't document what a tool already prints.** If `man`, `--help`, `qconf` or
  `module` answers it, cite the command and document only the SCC-specific part.
  Each reference has an *Ask the tool* section for this.
- **After editing a reference, run the checker:**
  ```bash
  ./scripts/check-references.sh              # tiers A+B
  ./scripts/check-references.sh --corpus     # + /share/pkg.8 frequency bands
  ./scripts/check-references.sh --self-test  # prove the assertions can fail
  ```
  `FAIL` = a structural claim broke; `WARN` = a quantity drifted legitimately.
  It is **strictly read-only** — it never submits a job, runs `newpkg`, or
  provokes a reaper. Keep it that way: enforcement thresholds are verified by
  *reading config* (e.g. the GPU idle reaper's `my $period = 2`), never by
  triggering them. Claims that can't be checked safely are listed in the
  script's `DOC-SOURCED` section rather than silently skipped.
- When you learn a new SCC convention or constraint, encode it in the relevant
  skill/agent **and** reflect cross-cutting rules here so future sessions inherit
  the context.
