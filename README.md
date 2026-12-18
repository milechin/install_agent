# install_agent

Claude Code **skills and sub-agents** for installing software from source on the
BU [Shared Computing Cluster (SCC)](https://www.bu.edu/tech/support/research/computing-resources/scc/).
Audience: RCS staff.

---

## Quick start

**Prerequisite: be on a compute node, inside an interactive job.** Builds never run on
a login node — Claude checks for `$NSLOTS` and stops if it is unset. However you
normally get one (`qrsh`, a VS Code remote session, or an OnDemand desktop/terminal)
is fine, as long as the shell you launch Claude from is running on the compute node.

```bash
# Clone and enter the repo
git clone https://github.com/milechin/install_agent.git
cd install_agent

# Launch Claude with the repo loaded as a plugin (works from any directory)
claude --plugin-dir "$PWD"
```

Then, in the Claude session, ask for a **practice run** so nothing touches the real
`/share` trees:

```
/install-agent:scc-install-from-source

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

**First time only:** the skill needs a local clone of the private RCS wiki, or it stops at
step 0. Set it up first: [Set up the wiki clone](#set-up-the-wiki-clone-once).

---

## Set up the wiki clone (once)

The skill does not carry the install procedures itself. It reads the RCS installation
**wiki** (`bu-rcs/software_installation`, a private repo) from a **local clone**, and it
stops at step 0 if the clone is missing. The agent never fetches or updates the wiki; a
person does that, in a normal terminal, outside any sandbox.

You need read access to the `bu-rcs/software_installation` repository on GitHub. Then
pick one way to authenticate:

**A. Your own git login (simplest).** From an interactive terminal:

```bash
cd /path/to/install_agent
scripts/wiki-sync.sh update --as-me
```

`--as-me` uses the GitHub login your git already has stored. It refuses to run without a
terminal.

**B. A token file** (for a shared or unattended setup). Create a GitHub *fine-grained
personal access token* for the `bu-rcs/software_installation` repository with
**Contents: Read-only** and nothing else, save it in a file only you can read, and run
`update` without `--as-me`:

```bash
mkdir -p ~/.config/install_agent
read -rs T && printf '%s' "$T" > ~/.config/install_agent/wiki-token   # paste, press Enter
chmod 600 ~/.config/install_agent/wiki-token
scripts/wiki-sync.sh update
```

The token is read from that file, never from the command line, and is never stored in the
clone's git config. (If a fine-grained token cannot read wikis in your organization, a
classic token with `repo` scope is the fallback.)

**Where the clone goes.** By default it is a folder named `wiki` in the **directory you run the
script from**, normally your project or working directory:

```bash
cd ~/myproject                                      # your working directory
/path/to/install_agent/scripts/wiki-sync.sh update --as-me    # creates ~/myproject/wiki
claude --plugin-dir /path/to/install_agent          # launch from the same directory
```

The default follows the current directory, so launch Claude (and run `update`) from the same
place, or pin the location by setting `WIKI_DIR` to an **absolute path** in both
(the skill's scripts read `$WIKI_DIR`). The target must not already exist unless it is a clone:

```bash
export WIKI_DIR=$HOME/software_installation.wiki
scripts/wiki-sync.sh update --as-me
```

Add `wiki/` to the project's `.gitignore` if the working directory is a git repository.

`update` also writes the **page index** the agent uses to find the right wiki page, as
`$WIKI_DIR/.wiki-index.md`. It sits inside the clone, so nothing is ever written into the
plugin directory (a shared, read-only install of this plugin works).

**Check and refresh it.**

```bash
scripts/wiki-sync.sh info          # commit, how long ago it was fetched, whether the index is current (no network)
scripts/wiki-sync.sh status        # compares with GitHub; needs the token file or --as-me
scripts/wiki-sync.sh update --as-me   # fast-forward to the latest, rebuild the index
scripts/wiki-sync.sh index         # rebuild only the index from the clone as it is
```

The wiki changes over time, so run `update` now and then (the skill reports how old the
clone is and lets you decide). Run it **before** a sandboxed session: inside the sandbox
the clone is read-only and there is no token, so the agent can read the wiki but cannot
refresh it or its index. For the sandbox mounts, see
[running a plugin in scc-agent-sandbox](https://github.com/milechin/scc-agent-sandbox/blob/main/docs/claude-code.md#loading-a-plugin---plugin-dir).

**If it fails.**

- `... exists but is not a git clone; refusing to touch it`: the target directory already
  exists and has no `.git`. Remove it if it is empty (`rmdir`), or choose another `WIKI_DIR`.
- `401` / `403`: the token or login lacks access, the token expired, or the organization
  has not approved fine-grained tokens.
- `404`: the token cannot see the repository, or the wiki has no pages yet.
- `cannot write ...`: the clone or its parent directory is read-only for you; run `update`
  as a user who can write there.

---

## What is in here

This repo is **not** an application — it is a collection of agent definitions
that drive software installs into `/share/pkg.8`, plus the reference material
they read and the tooling that keeps that material honest:

| Path | Role |
|------|------|
| [`skills/scc-install-from-source/SKILL.md`](skills/scc-install-from-source/SKILL.md) | The 9-step install playbook (research → `newpkg` scaffold → prereqs → download → build → permissions → modulefile → test → promote). |
| [`agents/scc-build.md`](agents/scc-build.md) | Sub-agent that runs the approved build inside the interactive job and reports back. |
| [`references/`](references/) | Nine **general SCC facts** files — environment, Lmod, SGE, job failures, build failures, GPU/CUDA, MPI/OpenMP, containers, language ecosystems. Task-neutral; usable by any skill. |
| [`skills/scc-install-from-source/references/`](skills/scc-install-from-source/references/) | Seven **install-process** files — `newpkg`, the templates, install styles, testing/promotion, finding prior installs, upstream recipes (Spack/conda-forge/bioconda), and RCS conventions. |
| [`scripts/check-references.sh`](scripts/check-references.sh) | Proves the references are **accurate** — 152 read-only assertions (160 with `--net`). |
| [`tests/`](tests/) | Proves the references are **sufficient** — runs the agent against a real install and scores where it had to go looking. See [`tests/README.md`](tests/README.md). |

---

## Installing the skills

This repo is a Claude Code **plugin** named `install-agent`: `.claude-plugin/plugin.json`
at the root, with `skills/`, `agents/`, `references/` and `scripts/` beside it. The skill is
invoked as `/install-agent:scc-install-from-source` (plugin skills are namespaced).

### Load it for one session (no install)

```bash
git clone https://github.com/milechin/install_agent.git
claude --plugin-dir /path/to/install_agent     # from any directory
```

`--plugin-dir` uses the checkout in place, so edits take effect on the next session
or `/reload-plugins`.

### Install it permanently

Add the repo as a plugin marketplace or install from a local path with `/plugin`
(see `claude plugin --help`). A marketplace install copies the plugin into
`~/.claude/plugins/cache/`, so the wiki clone path (`$WIKI_DIR`) and the token file
stay where `scripts/wiki-sync.sh` documents them, not inside the plugin; the generated wiki index is written
inside the clone too, so the plugin directory is never written to and a read-only shared install works.

### Verify the install

Inside Claude Code, type `/` and confirm `install-agent:scc-install-from-source` appears in
the skill list, or just invoke it:

```
/install-agent:scc-install-from-source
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
/install-agent:scc-install-from-source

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
rules, and [`SKILL.md`](skills/scc-install-from-source/SKILL.md) for the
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
