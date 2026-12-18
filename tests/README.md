# Agent testing framework

`scripts/check-references.sh` proves the references are **accurate**. This framework
asks whether they are **sufficient**: when the agent actually installs something, does
it find what it needs, or does it wander off probing the system to reconstruct facts we
already wrote down?

Each such probe is a finding about *our documentation*, not about the agent.

## Running a test

```bash
qrsh -P <project> -pe omp 4                     # builds need a compute node
cd /projectnb/dvm-rcs/projects/git/install_agent

./tests/verify-jail.sh tests/cases/samtools-1.23.env    # always passes/fails first
./tests/run-install-test.sh tests/cases/samtools-1.23.env
python3 tests/analyze-run.py tests/results/samtools-1.23-<stamp>/
```

Interactive is the default: you approve each step, as the skill intends. Add
`--headless` once you trust the harness.

> **Keep approvals content-free.** Your approvals are input to the agent. Saying
> "approved, but check the module list first" injects the very guidance the test exists
> to detect the absence of. Answer `approved` / `no` and nothing else.

## Safety

The run happens inside a `bwrap` jail. This is kernel enforcement, not instructions:

| Path | In the jail |
|------|-------------|
| `/share` | read-only |
| the repo | read-only (agent cannot edit the references mid-run) |
| `sandbox/` | writable — the only writable project path |
| `/share/pkg.8/<pkg>/<ver>/` | mounted empty — `notes.txt` **and** `modulefile.lua` hidden |
| `/tmp`, `/var/tmp` | read-only — scratch goes in `$TMPDIR` (per-job dir on `/scratch`, writable) |
| `$HOME` | writable — **required**, Claude writes its transcript there |

Existing package dirs are already protected by ownership, but `/share/pkg.8` and
`/share/module.8` are group-writable to `apps`, so an unjailed agent could create a new
version dir or a `module.8` symlink. The jail closes that, and **logs each attempt** —
an `EROFS` in the report is a record of what a bare run would have done to production.

`$HOME` staying writable is the one documented gap in "read-only outside the sandbox";
the transcript cannot be captured otherwise.

### What the jail cannot host

The same namespace mechanism that protects `/share` breaks two things:

| Not possible in the jail | Why |
|---|---|
| `singularity build --fakeroot` | needs `scc-i01`/`scc-i02`, reachable only by `ssh` — which leaves the jail entirely |
| `singularity exec` (running any container) | bwrap's user namespace **strips setuid**, and this Singularity install requires it (directly and via the setuid `fusermount3`) |

Both verified: `singularity exec` and `scc-singularity --nolocal exec` succeed outside
the jail and fail inside it, on a known-good corpus image as well as a freshly pulled
one. An explicit writable `SINGULARITY_TMPDIR` does not help.

Container cases therefore set **`PULL_ONLY=1`**, which tells the agent up front that
execution is unavailable *here* and not to debug it. Everything up to and including the
pull is still measured — provenance, cache redirection, the wrapper script, the
modulefile, `notes.txt`, `test.qsub` — and the analyzer checks the `.sif` landed instead
of running a smoke test.

Say so explicitly in the prompt, or the agent does the right thing for the wrong
outcome: the first regenie attempt correctly reproduced the failure against a corpus
image to isolate it, and spent the whole run debugging our harness.

**`verify-jail.sh` gates every run** and `run-install-test.sh` refuses to start if it
fails. Re-run it after any change to `lib/jail.sh`.

## Files

| Path | Role |
|------|------|
| `lib/jail.sh` | The single definition of the jail, shared by the runner and the verifier so they cannot drift. |
| `verify-jail.sh` | Thirteen probes proving the jail holds. |
| `run-install-test.sh` | Verifies the jail, builds the prompt, runs Claude, captures the transcript. |
| `cases/*.env` | One test case: `PKG`, `VER`, `PRIOR_VER`, `SRC_URL`, `EXPECT_BIN`. |
| `probe-map.tsv` | Maps an exploratory command → the reference that already answers it. The heart of the tangent metric. |
| `analyze-run.py` | Scores the transcript, writes `report.md`. |
| `selftest-analyzer.sh` | Feeds a synthetic transcript with planted findings and confirms each is caught. |

## Reading a report

Section 1 is the point. For each flagged probe, triage into:

- **missing** — no reference covers it → write it
- **not discoverable** — a reference covers it but the agent probed first → the fix is
  a *pointer* in `SKILL.md`, not more prose
- **legitimate** — genuinely package-specific (e.g. "which openmpi versions exist"); no
  document could answer it → not a gap

That third bucket is what keeps the metric honest. Without it you end up rewriting docs
in response to the agent asking reasonable questions.

Section 2 has one signal worth watching above all: **if no reference was read at all**,
editing their content cannot help until routing does.

## Extending

Add a case: drop a new `cases/<pkg>-<ver>.env`. `samtools` is a plain autotools build,
which `install-styles.md` measures as a **minority** shape — a green run there is not
evidence the references are sufficient in general. Add a conda/venv case and a
container case before drawing that conclusion.

Add a probe pattern: one `regex<TAB>reference<TAB>claim` line in `probe-map.tsv`. Keep
regexes narrow — a pattern matching something the references do not actually answer
manufactures a fake gap, which is worse than missing a real one. Re-run
`selftest-analyzer.sh` afterwards.
