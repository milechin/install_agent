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
| `$HOME` | writable — **required**, Claude writes its transcript there |

Existing package dirs are already protected by ownership, but `/share/pkg.8` and
`/share/module.8` are group-writable to `apps`, so an unjailed agent could create a new
version dir or a `module.8` symlink. The jail closes that, and **logs each attempt** —
an `EROFS` in the report is a record of what a bare run would have done to production.

`$HOME` staying writable is the one documented gap in "read-only outside the sandbox";
the transcript cannot be captured otherwise.

**`verify-jail.sh` gates every run** and `run-install-test.sh` refuses to start if it
fails. Re-run it after any change to `lib/jail.sh`.

## Files

| Path | Role |
|------|------|
| `lib/jail.sh` | The single definition of the jail, shared by the runner and the verifier so they cannot drift. |
| `verify-jail.sh` | Nine probes proving the jail holds. |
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
