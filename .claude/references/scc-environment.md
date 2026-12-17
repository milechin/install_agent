# SCC environment

What this covers: the operating system, the filesystem layout, quotas and retention, and
the hard constraints of the machine. **General SCC facts** — nothing here is specific to any
one task. RCS install practice is in
[rcs-conventions.md](../skills/scc-install-from-source/references/rcs-conventions.md).

## At a glance

| | |
|---|---|
| OS | AlmaLinux 8.10 (Cerulean Leopard), RHEL family (`ID_LIKE=rhel centos fedora`) |
| RCS OS tag | `alma8` — returned by `/usr/local/etc/distro` |
| Package root | `/share/pkg.8` |
| Module root | `/share/module.8` — 14 category dirs |
| Scheduler | SGE / Grid Engine (see [sge-job-settings.md](sge-job-settings.md)) |
| Lmod | 8.x — see [lmod.md](lmod.md) |
| Root access | none — no `sudo`, no working OS package manager |

## The OS-generation suffix

`/usr/local/etc/distro` returns an OS tag, and the `.7` / `.8` suffixes on the `/share`
trees correspond to it. `newpkg` reads this tag to pick its target root (from its
`check_sharepkg()`):

| `distro` output | Package root | Fallback root consulted for prior installs |
|---|---|---|
| `alma8` | `/share/pkg.8` | `/share/pkg.7` |
| `centos7` | `/share/pkg.7` | `/share/pkg` |
| `centos6` | `/share/pkg` | `/share/pkg.7` |

`distro` also recognises `alma9`. `/share/pkg.9` and `/share/module.9` exist to support
testing AlmaLinux 9 on nodes that run it; they are not used for AlmaLinux 8 software.

What each tree holds, why published modules often resolve into `/share/pkg.7`, and how to
tell which generation a module belongs to are on the wiki page
`Lmod-and-the-SCC-Module-Tree`, section "Where software and modulefiles live"
([wiki.md](wiki.md)).

```bash
ls -d /share/pkg /share/pkg.7 /share/pkg.8       # the three package roots
```

## Filesystem map

| Path | What it is |
|---|---|
| `/share/pkg.8/<pkg>/<version>/` | Where an installed package's files live |
| `/share/module.8/<category>/<pkg>/<version>.lua` | Symlink exposing a package to Lmod |
| `/share/module.8/test/` | A category dir that is **not** on the default `MODULEPATH` |
| `/share/pkg.7`, `/share/pkg`, `/share/module.7`, `/share/pkg.9`, `/share/module.9` | Prior OS generations, and the AlmaLinux 9 test trees |
| `/projectnb/<project>/` | Project group space |
| `/scratch/<...>` | Node-local scratch |
| `$TMPDIR` | Per-job directory under `/scratch`, removed when the job ends |
| `$HOME` (`/usr1/...`, `/usr2/...`, …) | User home, quota-limited |

`$TMPDIR` in a live job resolves to a path like `/scratch/7118577.1.p16` — the job ID
is in the name, and it disappears with the job. Anything that must outlive the job
cannot be stored there.

## Quotas and retention

Per BU's documentation:

| Location | Quota | Protection |
|---|---|---|
| Home (`/usr1`…`/usr4/<status>/<user>`) | **10 GB soft, 11 GB hard** | Snapshots + off-site backup |
| `/project/<name>` | 200 GB | Backed up to another location nightly |
| `/projectnb/<name>` | 800 GB standard (expandable by purchase) | Hardware RAID + daily snapshots — despite the "nb" (no backup) name |
| `/restricted/project/<name>` | 200 GB | As `/project` |
| `/restricted/projectnb/<name>` | 800 GB | As `/projectnb` |
| `/scratch` | not quota'd | **Files deleted after 31 days**; node-local |

(The storage-quotas page also describes a 1 TB free baseline per project; the two pages
differ, so check the current figure rather than trusting either number here.)

Checking usage:

```bash
quota -s                          # home directory usage vs quota
pquota -u                         # project space, broken down by user
du -s .[^.]* * | sort -n          # find what is consuming a directory
```

Two facts that matter during installs:

- **Exceeding the home hard limit locks you out.** The soft limit can be exceeded for up
  to 7 days; at the hard limit you cannot write files, which includes being unable to log
  in. BU's docs name `~/.cache` and `~/.local` as the usual culprits, **specifically from
  pip installs** and RStudio caches. This is why package caches are redirected to
  `$TMPDIR` (e.g. `CONDA_PKGS_DIRS=$TMPDIR/pkgs`) rather than left in `$HOME`.
- **`/scratch` is node-local and reaped at 31 days.** Another node's scratch is reachable
  at `/net/scc-xx#/scratch` — useful when work was staged on a different node than the
  one you are now on.

## Package directory permissions

The package directory layout (`DIST`, `src`, `build`, `install`, `test`, `notes.txt`,
`modulefile.lua`) is documented on the wiki, in step 4 of
`Basics: How to Install a Software Module (Basics)` ([wiki.md](wiki.md)). What it does not
say is how `newpkg` sets the modes:

The package *name* directory (one level up) is created mode `775`, and if the creating
user is in the `apps` group it is `chgrp apps` + setgid, so other `apps` members can add
versions later.

The version directory and its five subdirectories are plain `mkdir` with no `-m`, so their
mode comes from the installer's umask; setgid is inherited from the package directory.
Most are `drwxr-sr-x` — only the installer can write inside — which is why one staff
member's install is not editable by another without `chmod`.

A package directory created some other way can lack group write. Then `newpkg` run by
anyone but its owner cannot create a version directory in it: `test -w /share/pkg.8/<pkg>`
fails even for an `apps` member. Check before scaffolding a new version of an existing
package, and ask the owner to `chmod g+w /share/pkg.8/<pkg>` (the package directory only).

Worked example to read before anything else: `/share/pkg.8/palm/25.10/`.

## Login nodes vs compute nodes

The observable difference is the SGE job environment. Inside a job, `NSLOTS`, `PE`,
`QUEUE`, `JOB_ID` and `PE_HOSTFILE` are set; outside one they are unset. So:

```bash
echo "host=$(hostname)  NSLOTS=${NSLOTS:-UNSET}"
```

`NSLOTS=UNSET` means this shell is not inside a job. Known login/interactive hosts
include `scc1`, `scc2`, `scc4`, `scc-ondemand1`, `scc-ondemand2`, `geo`.

**Login nodes are actively policed.** A reaper kills any process exceeding **15 minutes
of CPU time** on a login node and emails the user from `root@scc.bu.edu`. BU's docs
describe login nodes as intended for "file editing, file transfer, compilation and light
debugging" — so a small compile there is sanctioned, but a package build is not going to
finish. `SKILL.md` requires all builds to run inside a job, which is stricter than BU's
wording and is the safe reading.

On compute nodes a separate reaper terminates jobs that use **more processors than they
were allocated** — see the reaper table in
[sge-job-settings.md](sge-job-settings.md), which is also where the rest of the job
environment is documented.

## No root

- `sudo` is unavailable.
- `dnf`, `yum`, `apt`, `rpm -i` cannot install anything: they require root and the OS
  package DB is not writable.
- Dependencies therefore come from `module load` or from a source build into the
  package directory. Language-level user installs that need no root (`pip`, `conda`,
  `python -m venv`) work — see [install-styles.md](../skills/scc-install-from-source/references/install-styles.md).
- `singularity build --fakeroot` works without real root — see
  [containers-singularity.md](containers-singularity.md).

## When installing software

Task-specific notes for the install workflow — the facts above stand on their own.

- **Write scope.** An install writes only inside its own `/share/pkg.8/<pkg>/<version>/`
  directory; the `/share/module.8` symlinks are the one exception and are approval-gated.
  See `SKILL.md`.
- **The package directory layout** (`DIST src build install test` + `notes.txt` +
  `modulefile.lua`) is produced by `newpkg` — never hand-created. See
  [newpkg.md](../skills/scc-install-from-source/references/newpkg.md).
- **Keep build caches off `$HOME`** — redirect pip/conda caches to `$TMPDIR`. See
  [language-ecosystems.md](language-ecosystems.md).
- **`/scratch` is reaped at 31 days**, so container staging and build scratch must not be
  treated as durable.

## Ask the tool

| Question | Command |
|---|---|
| Which OS tag am I on? | **`/usr/local/etc/distro`** — the same call `newpkg` makes |
| What is the OS release? | `cat /etc/os-release` |
| Which `/share` trees exist? | `ls /share/` |
| Am I over quota? | `quota -s`, `pquota -u` |
| Am I inside a job? | `echo "${NSLOTS:-UNSET}"` |
| Where is my per-job scratch? | `echo $TMPDIR` |

This file documents what those don't say: the `distro`-to-package-root mapping, the quota
figures and retention policy, and the `newpkg` permission model.

## Verify these facts

```bash
cat /etc/os-release                      # AlmaLinux 8.10
/usr/local/etc/distro                    # alma8
ls /share/                               # pkg, pkg.7, pkg.8, pkg.9, module.7, module.8, module.9, ...
ls /share/pkg.8 | wc -l
ls /share/pkg.8/*/*/notes.txt | wc -l
ls /share/module.8/                      # 14 category dirs
ls /share/pkg.9 | wc -l                  # exists, empty: AlmaLinux 9 test tree
echo "$TMPDIR"; echo "NSLOTS=${NSLOTS:-UNSET}"
ls /share/pkg.8/palm/25.10/              # DIST build install modulefile.lua notes.txt src test
grep -n 'sharepkg=' $SCC_NEWPKG_DIR/newpkg   # the suffix mapping
grep -n 'mkdir' $SCC_NEWPKG_DIR/newpkg       # -m 775 only on the package dir; version dirs are plain mkdir
stat -c '%A' /share/pkg.8/*/ | sort | uniq -c                 # package dirs: modes in use
stat -c '%A' /share/pkg.8/*/*/ | sort | uniq -c               # version dirs: modes in use
find /share/pkg.8 -mindepth 1 -maxdepth 1 -type d ! -perm -g+w   # package dirs lacking group write
quota -s; pquota -u                      # current quota usage
```

## Further reading

BU's public SCC documentation — re-read when a quota or policy here looks stale, or cite
a page to the user when explaining a constraint:

| Page | Covers |
|---|---|
| <https://www.bu.edu/tech/support/research/system-usage/> | Top of the system-usage tree |
| <https://www.bu.edu/tech/support/research/system-usage/using-file-system/file-system-structure/> | Every filesystem, its purpose and backup status |
| <https://www.bu.edu/tech/support/research/system-usage/using-file-system/storage-quotas/> | Quota figures, `quota -s` / `pquota -u`, what happens over quota |
| <https://www.bu.edu/tech/support/research/system-usage/using-file-system/file-permissions/> | Permissions and group access |
| <https://www.bu.edu/tech/support/research/system-usage/using-file-system/recovering-lost-files/> | Snapshots and restores |
| <https://www.bu.edu/tech/support/research/system-usage/running-jobs/best-practices/> | What login nodes may be used for |
| <https://www.bu.edu/tech/support/research/system-usage/running-jobs/process-reaper/> | The 15-minute login-node CPU limit and the other reapers |
| <https://www.bu.edu/tech/support/research/system-usage/connect-scc/> | Connecting: OnDemand, SSH, X forwarding, VNC |
| <http://scv.bu.edu/documents/SCC_CheatSheet.pdf> | One-page usage cheat sheet |
