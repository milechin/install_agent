# Singularity containers on the SCC

What this covers: the container runtime as installed here and the `scc-singularity`
wrapper — what it actually does, verified by reading it — plus the image cache and the
sandbox workflow. **General SCC facts.**

## Where the procedure lives

The procedure for installing a container as a module is on the wiki
([wiki.md](wiki.md) says how to read it): `Installing-a-module-inside-of-a-Singularity-container`.
It links BU's own pages as the ground truth for the commands, and covers:

| Topic | Wiki section |
|---|---|
| When a container is the right install, and how to find existing ones | "When to install software as a Singularity container" |
| Build or pull the image, where each file goes in the package directory, the wrapper script, cleanup | "Installing a container as a module", Steps 1 to 4 |
| Converting a Dockerfile with `spython`; Docker conversion errors | "Converting Dockerfile to Singularity", "Docker conversion errors" |
| Definition files and case studies | "Custom def files", "Case Studies" |
| Ubuntu base-image gotchas (tzdata, Dialog, `/scratch` missing, `libQt5Core`) | "Ubuntu Containers" |
| VirtualGL and 3D rendering | "Container Build for 3D Rendering" |
| A container that runs out of space in `/tmp` | "The container runs out of space in /tmp" |

The container build nodes are `scc-i01` and `scc-i02`; `--fakeroot` is available only
there. `singularity pull` and `singularity exec` have no such restriction, so an install
that pulls a prebuilt image runs on an ordinary compute node. The build node is reached by
`ssh`, not `qrsh`, so `$NSLOTS` is unset there. That is expected.

**Roughly 1 in 12 installs** contain a real singularity command. A naive
`grep -li singularity` overstates that by about **8×**, because `template_notes.txt`
carries an unconditional boilerplate line — see
[finding-prior-installs.md](../skills/scc-install-from-source/references/finding-prior-installs.md).

## What's installed

| | |
|---|---|
| Runtime | **SingularityCE**, `/usr/local/bin/singularity` (`singularity --version`) |
| Apptainer | not present under that name; BU's pages say it replaces Singularity in January 2027 |
| SCC wrapper | `/usr/local/bin/scc-singularity` → `/share/singularity/utils/scc-singularity` |
| Site tree | `/share/singularity/{images,utils}` |

## scc-singularity

Run `scc-singularity` with no arguments for its own usage text. It is a command
*generator*: it assembles a `singularity` invocation and runs it. **`--scc-preview` prints
the exact command it would run** — use that rather than trusting any list here:

```bash
scc-singularity --scc-preview exec my_container.sif true
```

Its behavior, read from the script:

**1. It supplies the bind list for you.** For the `shell`, `exec` and `run` subcommands it
appends `-B <dir>` for every SCC filesystem that exists on the host — the `/share`, `/usr#`,
`/project*`, `/restricted`, `/rproject*`, `/scratch`, `/net`, `/ad` and SGE spool trees —
plus `/usr/local` **unless `--nolocal` is given**, plus `/var/lib/dbus/machine-id` when
present. `--scc-preview` shows the current list verbatim.

This is why hand-written `-B` lists in older `notes.txt` files are long: those call
`singularity` directly, bypassing the wrapper.

**2. It adds `-e` (clean environment) automatically** unless the arguments already
contain ` -e `.

**3. It adds `--nv` automatically** when `/dev/nvidia?` exists on the host and you did
not pass `--nv` yourself. So GPU passthrough happens by default on GPU nodes.

**4. It forwards six host variables into the container** by exporting
`SINGULARITYENV_<VAR>` for each that is set:

```
CUDA_VISIBLE_DEVICES   DISPLAY   NSLOTS   TMPDIR   USER   VGL_DISPLAY
```

**5. `myshell`** as the subcommand becomes `exec /usr/local/etc/sge/shell -l`. BU documents
why this exists: a plain `singularity shell` "will not provide full environment settings
required to interact with modules and other SCC provided features" — so
`scc-singularity myshell <image>` is the way to get an interactive shell that behaves like
an SCC login shell.

**6. It does not quote arguments.** The loop over `@ARGV` appends each argument to one
string, which is handed to `system()`, so the shell re-splits it. `--scc-preview` shows
the result:

```
$ scc-singularity --scc-preview exec x.sif echo "a b" "it's"
/usr/bin/singularity exec -e  -B /share ... x.sif echo a b it's
```

The quotes are gone; an argument with a space becomes two, and an apostrophe is left for
the shell to parse.

**7. It discards the exit status.** The last statement is `system($singularity_command);`
with no `exit` after it, so the script ends 0 whatever ran. `scc-singularity exec <img>
false` returns 0, and so does pointing it at an image that does not exist, where plain
`singularity` exits 255.

Bind flags are added **only** for `shell`/`exec`/`run`. Other subcommands (`build`,
`pull`, `inspect`) pass through unmodified.

## The environment-passthrough mechanism

A container does not inherit the host environment, and `-e` explicitly clears it.
`SINGULARITYENV_<VAR>=value` on the host sets `<VAR>=value` inside. That is the general
mechanism the wrapper uses for its six variables, and the same one you use for anything
else:

```bash
export SINGULARITYENV_LD_LIBRARY_PATH=/usr/local/nvidia/lib:/usr/local/nvidia/lib64:...
```

`LD_LIBRARY_PATH` in particular does not carry over; inside a container it is whatever the
image sets. `deepvariant/1.6.1`'s notes record one observed value —
`/usr/local/nvidia/lib:/usr/local/nvidia/lib64:/.singularity.d/libs` — but check the image
rather than assuming it.

## The image cache

`singularity pull` and `build` cache images and OCI blobs under `~/.singularity/cache`
unless `SINGULARITY_CACHEDIR` points elsewhere (documented by `singularity cache list
--help`). Container images run to hundreds of MB or several GB each, and BU's storage
documentation names a full home quota as a condition under which you cannot write files
at all, including being unable to log in.

**A login shell sets it for you.** `/usr/local/etc/profile` sets `SINGULARITY_CACHEDIR`
to a directory under `/scratch`, and `TMPDIR=/scratch`, in login shells. A non-login
command such as `ssh scc-i01 'env'` sets neither, so check before assuming:

```bash
echo "$SINGULARITY_CACHEDIR"
singularity cache list                 # what is cached now, and how much space
singularity cache clean                # or clear it afterwards
```

Nextflow-driven installs use a separate variable for the same purpose,
`NXF_SINGULARITY_CACHEDIR` (`metontiime/2.1.0/notes.txt` sets it). Setting one does
not set the other.

## Building without root (sandbox workflow)

`singularity build --help` documents the flags; the two that matter on the SCC are
**`-f, --fakeroot`** ("build using user namespace to fake root" — what makes image builds
possible with no `sudo`) and **`-s, --sandbox`** (a writable chroot directory instead of a
`.sif`).

The sequence that matters is pull-or-build → explode to sandbox → edit → repack:

```bash
singularity pull docker://<image>[:tag]              # or: build --fakeroot out.sif recipe.def
singularity build --sandbox --fakeroot box/ in.sif
singularity shell --fakeroot --writable box/
singularity build --fakeroot out.sif box/
```

The sandbox route is how the corpus patches images that cannot be fixed from outside:
editing the `/singularity` entrypoint script, installing a missing package inside, or
copying a LICENSE file or test dataset out of the image.

⚠️ **The two sources disagree about sandboxes.** An older RCS procedure used
`singularity build --sandbox --fakeroot <dir> <sif>`; BU's public building page says
*"Don't use the `--fakeroot` while unpacking."* Both agree `--fakeroot` is needed to
**write** into a sandbox (`shell --fakeroot --writable`). The wiki follows BU. If unpacking
fails one way, try the other, and record which worked in `notes.txt`.

## GPU

`--nv` binds the host NVIDIA driver stack into the container, and `scc-singularity` adds it
automatically when `/dev/nvidia?` is present. Everything else GPU-specific — env passthrough
for CUDA libraries inside the image, `$CUDA_VISIBLE_DEVICES`, the GPU reapers — is in
[gpu-and-cuda.md](gpu-and-cuda.md).

## Wrapper scripts

A wrapper around `scc-singularity` cannot rely on its exit status or its argument
handling (facts 6 and 7 above). Take both from the generated command instead: run the
first line of `scc-singularity --scc-preview exec <img> <cmd> <args>` yourself, with each
argument pre-quoted (`printf '%q'`). Checked on a real image: `false` through
`scc-singularity exec` returns 0, through the preview line it returns 1; arguments with
spaces survive only the pre-quoted preview form. The same blind spot applies to a
`test.qsub` that checks `$?` around the container — it passes whatever happens, so prove
the check can fail before trusting it.

## When installing software

Task-specific notes for the install workflow — the facts above stand on their own.

- **Build on `scc-i01`/`scc-i02`**, and follow the wiki page for where each artifact goes
  and for cleanup ([wiki.md](wiki.md)).
- **A wrapper around `scc-singularity`** must not rely on its exit status or argument
  handling (see "Wrapper scripts").
- Container installs are a minority of the corpus — find them with the recipe in
  [finding-prior-installs.md](../skills/scc-install-from-source/references/finding-prior-installs.md).

## Ask the tool

| Question | Command |
|---|---|
| What does `scc-singularity` accept? | `scc-singularity` with no arguments |
| **What will it actually run — binds, `-e`, `--nv`?** | **`scc-singularity --scc-preview <subcmd> <img> true`** |
| What does a `singularity` flag do? | `singularity <subcmd> --help`, `singularity --version` |
| What is in a `.sif` already? | `singularity inspect <img>`, `singularity inspect --deffile <img>` |
| Definition-file syntax | <https://docs.sylabs.io/guides/latest/user-guide/> |

This file documents what those don't say: what `scc-singularity` really does, the image
cache, and the sandbox workflow.

## Verify these facts

```bash
singularity --version
command -v singularity scc-singularity
ls -l /usr/local/bin/scc-singularity        # -> /share/singularity/utils/scc-singularity
grep -n 'scc_help\|@dirs\|preserve_env_vars' /usr/local/bin/scc-singularity   # help, binds, forwarded vars
grep -n 'cleanenv\|use_nvidia\|bind_string' /usr/local/bin/scc-singularity   # -e / --nv / bind injection
singularity build --help | grep -E 'fakeroot|sandbox'
scc-singularity --scc-preview exec /path/to/image.sif true   # see the generated command
scc-singularity --scc-preview exec /path/to/image.sif echo "a b" | head -1   # args come back unquoted
tail -n 8 /usr/local/bin/scc-singularity        # last statement is system(...); no exit follows it
grep -lIi -e 'singularity build' -e 'singularity pull' -e 'singularity exec' \
          -e 'singularity run' -e 'singularity shell' -e 'scc-singularity' \
          /share/pkg.8/*/*/notes.txt | wc -l
```

## Further reading

| Source | Covers |
|---|---|
| [wiki.md](wiki.md) | The wiki's Singularity page |
| <https://www.bu.edu/tech/support/research/software-and-programming/containers/> | Why Singularity was chosen for the SCC |
| <https://www.bu.edu/tech/support/research/software-and-programming/containers/singularity/> | `scc-singularity` usage, binds, `--nolocal`, `myshell` |
| <https://www.bu.edu/tech/support/research/software-and-programming/containers/building/> | **The `scc-i01`/`scc-i02` build nodes and `--fakeroot`** |
| <https://www.bu.edu/tech/support/research/software-and-programming/containers/scc-centos7> | The CentOS 7 container, used where Alma 8 changes results (e.g. FreeSurfer) |
| <https://docs.sylabs.io/guides/latest/user-guide/> | SingularityCE user guide — definition files, `--fakeroot`, sandbox workflow, bind semantics |
| <https://www.bu.edu/tech/support/research/system-usage/running-jobs/process-reaper/> | GPU reapers, which apply to containers run with `--nv` |
