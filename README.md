# install_agent

Claude Code **skills and sub-agents** for installing software from source on the
BU [Shared Computing Cluster (SCC)](https://www.bu.edu/tech/support/research/computing-resources/scc/).
Audience: RCS staff.

---

## Quick start

Active branch: **`install_software_v2`**.

**Prerequisite: be on a compute node, inside an interactive job.** Builds never run on
a login node — Claude checks for `$NSLOTS` and stops if it is unset. However you
normally get one (`qrsh`, a VS Code remote session, or an OnDemand desktop/terminal)
is fine, as long as the shell you launch Claude from is running on the compute node.

```bash
# Clone and enter the repo
git clone -b install_software_v2 https://github.com/bu-rcs/scc-agents.git install_agent
cd install_agent

# Launch Claude from inside the repo — the skill is picked up automatically
claude
```

Then, in the Claude session, ask for a **practice run** so nothing touches the real
`/share` trees:

```
/scc-install-from-source

Practice run, please. Install zlib 1.3.1 into a sandbox.
Use ./sandbox as the sandbox directory.
```

The words **"practice run"** (or "sandbox" / "dry run") are what flip the skill into
sandbox mode; it mirrors the production layout under the directory you name and
substitutes those roots everywhere. Naming the directory up front just saves it from
asking. Then:

- It proposes **one step at a time** and waits for your approval — answer `approved`
  or say what to change. It will not run the workflow on its own.
- It writes only inside the sandbox package directory. Anything outside, including
  module symlinks, needs its own explicit approval.
- Nine steps, ending with a test and a promotion you also approve.

For a real install, drop the practice wording and it uses `/share/pkg.8` — read
[Sandbox (practice) mode](#sandbox-practice-mode--start-here) and the operating rules
in the skill first.

---

## What is in here

This repo is **not** an application — it is a collection of agent definitions
that drive software installs into `/share/pkg.8`, plus the reference material
they read and the tooling that keeps that material honest:

| Path | Role |
|------|------|
| [`.claude/skills/scc-install-from-source/SKILL.md`](.claude/skills/scc-install-from-source/SKILL.md) | The 9-step install playbook (research → `newpkg` scaffold → prereqs → download → build → permissions → modulefile → test → promote). |
| [`.claude/agents/scc-build.md`](.claude/agents/scc-build.md) | Sub-agent that runs the approved build inside the interactive job and reports back. |
| [`.claude/references/`](.claude/references/) | Nine **general SCC facts** files — environment, Lmod, SGE, job failures, build failures, GPU/CUDA, MPI/OpenMP, containers, language ecosystems. Task-neutral; usable by any skill. |
| [`.claude/skills/scc-install-from-source/references/`](.claude/skills/scc-install-from-source/references/) | Seven **install-process** files — `newpkg`, the templates, install styles, testing/promotion, finding prior installs, upstream recipes (Spack/conda-forge/bioconda), and RCS conventions. |
| [`scripts/check-references.sh`](scripts/check-references.sh) | Proves the references are **accurate** — 152 read-only assertions (160 with `--net`). |
| [`tests/`](tests/) | Proves the references are **sufficient** — runs the agent against a real install and scores where it had to go looking. See [`tests/README.md`](tests/README.md). |

---

## Installing the skills

A skill is available to Claude Code whenever its `SKILL.md` (and any companion
agents) live under a `.claude/` directory that Claude can see — either the
**project** you launch Claude in, or your **user-level** config. Pick one:

### Option A — Use them in place (project scope)

If you clone this repo and run `claude` **from inside it**, the skill and agent
are picked up automatically from this repo's `.claude/` — no install step
needed. This is the simplest path and what the
[Sandbox (practice) mode](#sandbox-practice-mode--start-here) section below assumes.

```bash
git clone -b install_software_v2 https://github.com/bu-rcs/scc-agents.git install_agent
cd install_agent
claude        # /scc-install-from-source is already available
```

### Option B — Install user-wide (available in every project)

Copy the skill and agent into your personal `~/.claude/` so they work no matter
which directory you launch Claude from:

```bash
# from a checkout of this repo
mkdir -p ~/.claude/skills ~/.claude/agents ~/.claude/references
cp -r .claude/skills/scc-install-from-source ~/.claude/skills/
cp    .claude/agents/scc-build.md            ~/.claude/agents/
cp    .claude/references/*.md                ~/.claude/references/   # general SCC facts
```

> **Copy `references/` too.** The general SCC references (environment, Lmod, SGE,
> job/build failures, GPU, MPI, containers) live in `.claude/references/` rather than
> inside the skill, so other skills can use them. The skill's own references —
> `newpkg`, the templates, testing/promotion — travel with the skill directory.
> Omitting the shared set leaves cross-file links broken.

### Verify the install

Inside Claude Code, type `/` and confirm `scc-install-from-source` appears in
the skill list, or just invoke it:

```
/scc-install-from-source
```

---

## Sandbox (practice) mode — start here

Before touching the real `/share` trees, do a **practice run** in a disposable
sandbox. In sandbox mode the skill mirrors the production layout under a
directory you own and substitutes those roots everywhere, so nothing in
`/share/pkg.8` or `/share/module.8` is modified.

| Production path | Sandbox substitute |
|-----------------|--------------------|
| `/share/pkg.8` | `$SANDBOX/pkg.8` |
| `/share/module.8/test` | `$SANDBOX/module.8/test` |
| `/share/module.8` (promotion) | `$SANDBOX/module.8` |

### 1. Start an interactive job on a compute node

Builds **never** run on a login node — Claude checks `$NSLOTS` and stops if it is
unset. Any route to an interactive job works, as long as the shell you launch Claude
from is the one running on the compute node:

```bash
qrsh -P <your-project> -pe omp <cores>     # e.g. -pe omp 4
```

or a VS Code remote session, or an OnDemand desktop/terminal, attached to a compute
node. `$NSLOTS` is the core count the build parallelises against, so request the
cores you actually want the compile to use.

### 2. Launch Claude

```bash
cd /projectnb/dvm-rcs/projects/git/install_agent     # or your checkout
claude
```

### 3. Trigger the skill and ask for a practice run

In the Claude session:

```
/scc-install-from-source

Practice run, please. Install <package> <version> into a sandbox.
```

Saying **"practice run"** (or "sandbox" / "dry run") is what flips the skill into
sandbox mode. It will then **ask you where the sandbox should live**. Any
directory you own works; good choices:

- This repo's gitignored [`sandbox/`](sandbox/) directory — a handy default for
  in-repo testing.
- A scratch dir such as `$TMPDIR/scc-sandbox`.
- A project-space dir under `/projectnb/<project>/scc-sandbox`.

The skill creates the mirror layout for you (`$SANDBOX/pkg.8`,
`$SANDBOX/module.8/test`) and runs `newpkg` from there. When `newpkg` warns
*"We are not in /share/pkg.8. Continue?"*, answer `y` — that is expected in
sandbox mode.

> **Default is production.** If you don't ask for a practice/dry run, the skill
> installs into the real `/share/...` trees.

---

## How a run works

The skill walks the 9 steps one at a time and **waits for your approval before
each step** — it proposes the exact commands and files, you approve or amend,
then it runs them. Key guardrails enforced on every step:

1. **Approve every step** — nothing runs autonomously.
2. **Write scope** — writes go only inside the `newpkg` package dir
   (`<root>/<pkg>/<version>/`); any path outside it (notably the `module.8`
   symlinks) needs explicit per-path approval.
3. **No privileged installs** — no `sudo`, no `dnf`/`yum`/`apt`. Dependencies
   come from `module load` or are built from source.
4. **Deletes always need approval** — any directory wipe is its own
   approval-gated step naming the exact path (limited to `build/`/`install/`
   contents; never `DIST/` or `src/`).

The heavy compile in step 5 is delegated to the **`scc-build`** sub-agent, which
re-verifies the compute node, builds with `-j$NSLOTS`, installs into the package
dir, sets permissions, captures `build.log`, and reports back.

---

## Going to production

Once a practice run looks right, repeat the run **without** asking for a sandbox.
The skill then targets `/share/pkg.8` and, after tests pass, proposes the
approval-gated symlink steps that expose the modulefile under
`/share/module.8/test/...` and finally promote it to `/share/module.8/...`.

See [`CLAUDE.md`](CLAUDE.md) for the full SCC environment facts and operating
rules, and [`SKILL.md`](.claude/skills/scc-install-from-source/SKILL.md) for the
complete step-by-step playbook.

---

## Keeping the references honest

Two tools, answering two different questions.

### Are the references accurate?

```bash
./scripts/check-references.sh              # structural assertions
./scripts/check-references.sh --corpus     # + /share/pkg.8 frequency bands
./scripts/check-references.sh --self-test  # prove the assertions can fail
```

`FAIL` means a structural claim broke; `WARN` means a quantity drifted
legitimately. **Strictly read-only** — it never submits a job, runs `newpkg`, or
provokes a reaper. Run it after editing any reference.

### Are the references *sufficient*?

Accuracy is not the same as completeness. The test framework in
[`tests/`](tests/) answers the other question: when the agent actually installs
something, does it find what it needs in the references, or does it wander off
probing the system to reconstruct facts we already documented? Every such probe
is a finding about the **documentation**, not the agent.

```bash
qrsh -P <project> -pe omp 4                              # builds need a compute node
./tests/verify-jail.sh   tests/cases/samtools-1.23.env   # prove the sandbox first
./tests/run-install-test.sh tests/cases/samtools-1.23.env
python3 tests/analyze-run.py tests/results/<run>/
```

The run happens inside a `bwrap` jail where `/share` and the repo are read-only,
`sandbox/` is the only writable path, and the target version's directory is
mounted empty so the agent cannot read the finished answer. Blocked writes are
**recorded** — an `EROFS` in the report is evidence of what an unjailed run would
have done to production.

Full details, including how to read a report and how to add a case:
[`tests/README.md`](tests/README.md).
