# install_agent

Claude Code **skills and sub-agents** for installing software on the BU
Shared Computing Cluster (SCC). Audience: RCS staff. This repo is not an
application — it is a collection of agent definitions that drive software
installs on the SCC.

## Layout

| Path | What it is |
|------|-----------|
| `.claude/skills/scc-install-from-source/SKILL.md` | The install playbook (9 steps: research → `newpkg` scaffold → prereqs → download → build → permissions → modulefile → test → promote). |
| `.claude/agents/scc-build.md` | Sub-agent that executes the approved compile inside the interactive job and reports back. |
| `sandbox/` | A convenient disposable practice tree (gitignored). Practice mode actually prompts for any sandbox path; this one is just a handy default for in-repo testing. |

## Environment facts (the SCC)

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
2. `cd /projectnb/dvm-rcs/projects/git/install_agent` and run `claude`.
3. Trigger `/scc-install-from-source`. For a **practice run**, say so — the skill
   will ask for a sandbox directory (the repo's `sandbox/` is a fine choice) and
   use it instead of `/share` (see the skill's Practice mode).

## Adding / tuning skills and agents

- Skills: `.claude/skills/<name>/SKILL.md` with `name` + `description`
  frontmatter. Agents: `.claude/agents/<name>.md`.
- When you learn a new SCC convention or constraint, encode it in the relevant
  skill/agent **and** reflect cross-cutting rules here so future sessions inherit
  the context.
