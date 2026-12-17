# Singularity containers on the SCC

What this covers: the container runtime as installed here and the `scc-singularity`
wrapper — what it actually does, verified by reading it — plus where images may be built and
the documented base-image gotchas. **General SCC facts**; when to reach for a container and
how to package one as a module is in
[rcs-conventions.md](../skills/scc-install-from-source/references/rcs-conventions.md).

**Roughly 1 in 12 installs** contain a real singularity command. A naive
`grep -li singularity` overstates that by about **8×**, because `template_notes.txt` carries
an unconditional boilerplate line — see
[finding-prior-installs.md](../skills/scc-install-from-source/references/finding-prior-installs.md).

RCS wiki page referenced by every generated `notes.txt`:
<https://github.com/bu-rcs/software_installation/wiki/Installing-a-module-inside-of-a-Singularity-container>

## What's installed

| | |
|---|---|
| Runtime | **SingularityCE**, `/usr/local/bin/singularity` (`singularity --version`) |
| Apptainer | not present under that name |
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

A `%setup` section may need to create mount points that don't exist in the base image —
BU's building page calls out `/scratch` specifically:

```
%setup
    mkdir ${SINGULARITY_ROOTFS}/scratch
```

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

## Where builds must run

**There are two dedicated container build nodes: `scc-i01` and `scc-i02`**, and
`--fakeroot` privileges exist only there. BU's public documentation states this outright
("There are two dedicated nodes for building containers on the SCC. They are `scc-i01` and
`scc-i02`"), and RCS's internal procedure begins `ssh scc-i01`. Building from a `.def` file
has to happen on one of them.

**Check the host before proposing a build:**

```bash
hostname                      # must be scc-i01 or scc-i02 to build from a .def
```

Note what this implies for anything automated: the build node is reached by `ssh`,
not `qrsh`, so **`$NSLOTS` is unset there** and the usual "am I in a job?" test says
no. That is expected on a build node and is not a reason to refuse — but it does mean
the core-count checks that apply to a compute-node build do not apply in the same way.

`singularity pull` and `singularity exec` have no such restriction; only builds
needing `--fakeroot` do. A container install that pulls a prebuilt image from a
registry runs fine on an ordinary compute node.

⚠️ **The two sources disagree about sandboxes.** The RCS wiki uses
`singularity build --sandbox --fakeroot <dir> <sif>`; BU's public building page says
*"Don't use the `--fakeroot` while unpacking."* Both agree `--fakeroot` is needed to
**write** into a sandbox (`shell --fakeroot --writable`). If unpacking fails one way, try
the other, and record which worked in `notes.txt`.

Staging goes on that node's scratch, not in the package directory:

```bash
SING_DIR=/scratch/$USER/<pkg>
mkdir -p $SING_DIR
```

### Where each artifact ends up

| Artifact | Location |
|---|---|
| `.def` definition file | `$MODULE_DIR/DIST/` |
| Finished `.sif` | `$MODULE_DIR/install/bin/` |
| License file | `$MODULE_DIR/install/` |
| Wrapper script | `$MODULE_DIR/install/bin/` |

### The image cache fills `$HOME` by default

`singularity pull` and `build` cache images and OCI blobs under **`~/.singularity/cache`**
unless redirected — the variable is `SINGULARITY_CACHEDIR`, which the tool itself
documents (`singularity cache list --help`). Container images run to hundreds of MB or
several GB each, and BU's storage documentation names a full home quota as a condition
under which you cannot write files at all, including being unable to log in.

Redirect it to node-local scratch **before** pulling or building:

```bash
export SINGULARITY_CACHEDIR=$TMPDIR/singularity
singularity cache list                 # what is cached now, and how much space
singularity cache clean                # or clear it afterwards
```

Nextflow-driven installs use a separate variable for the same purpose,
`NXF_SINGULARITY_CACHEDIR` (`metontiime/2.1.0/notes.txt` sets it). Setting one does
not set the other.

### Cleanup

RCS's procedure marks this the **most important** post-install step, because the staging
copies are multi-GB and `~/.singularity` otherwise fills the home quota:

```bash
rm -rf /scratch/$USER
rm -f ~/.singularity
```

## Building without root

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

Converting a Dockerfile is done with `spython` (`pip install spython`, in a venv — there
is no `spython` module):

```bash
spython recipe Dockerfile Singfile
```

## Definition files

A `.def` file declares the base image and build steps. Base images RCS uses:

```
Bootstrap: library          # Sylabs library
From: ubuntu:22.04          # "latest" also resolved to 22.04 as of Dec 2025

Bootstrap: docker           # Xubuntu = Ubuntu + Xfce4, matching the SCC desktop;
From: hectorm/xubuntu:v126  # carries the libraries GUI software needs
```

Sections: `%setup` (runs on the host), `%post` (build steps inside), `%environment`
(runtime variables), `%runscript` (what `singularity run` executes).

Documented Ubuntu-base gotchas:

| Symptom | Cause / fix |
|---|---|
| A GUI timezone prompt blocks `apt install` | tzdata unconfigured. `ln -fs /usr/share/zoneinfo/America/New_York /etc/localtime`, then `DEBIAN_FRONTEND=noninteractive apt install -y tzdata` and `dpkg-reconfigure --frontend noninteractive tzdata` |
| `debconf: unable to initialize frontend: Dialog` | `apt-get install Dialog` |
| `apt install` fails writing to `/scratch` | The directory doesn't exist in the image — `mkdir /scratch` in `%post` |
| Cannot load `libQt5Core.so.5` | `strip --remove-section=.note.ABI-tag /usr/lib/x86_64-linux-gnu/libQt5Core.so.5` |
| `docker2singularity` env script fails with "reached EOF without closing quote" | Known conversion artifact (seen in `captk/1.9.0`) |

## /tmp space inside a container

`/tmp` inside the container maps to the host `/tmp` by default, which can be too small —
including during a build when `pip` runs. Map job scratch over it instead:

```bash
singularity build -B $TMPDIR:/tmp new.sif new.def
scc-singularity shell -B /scratch:/tmp some.sif
export SINGULARITY_BIND="$TMPDIR:/tmp"      # env-var form; comma-separate for more
```

## GPU

`--nv` binds the host NVIDIA driver stack into the container, and `scc-singularity` adds it
automatically when `/dev/nvidia?` is present. Everything else GPU-specific — env passthrough
for CUDA libraries inside the image, `$CUDA_VISIBLE_DEVICES`, the GPU reapers — is in
[gpu-and-cuda.md](gpu-and-cuda.md).

### 3D rendering

GPU-accelerated rendering needs VirtualGL inside the image. `scc-singularity` forwards
`VGL_DISPLAY`, so the `%runscript` can branch on it:

```bash
%runscript
    if [ -n "$VGL_DISPLAY" ]; then
        vglrun "$@"
    else
        "$@"
    fi
```

Install the **64-bit** `virtualgl` package (not `virtualgl32`) plus
`libturbojpeg0-dev libturbojpeg mesa-utils libgl1 libglx-mesa0`.

## When installing software

Task-specific notes for the install workflow — the facts above stand on their own.

- **Where each artifact belongs** in the package dir: `.def` in `DIST/`, the `.sif` in
  `install/bin/`, the license in `install/`, the wrapper in `install/bin/`.
- **Build on `scc-i01`/`scc-i02`**, stage in `/scratch/$USER`, and clean up afterwards —
  RCS flags the cleanup as the most important post-install step.
- **Ship a wrapper per user-facing executable**, named like the program with no `.sh`. The
  pattern is in [language-ecosystems.md](language-ecosystems.md).
- **A wrapper around `scc-singularity` cannot rely on its exit status or its argument
  handling** (facts 6 and 7 above). Take both from the generated command instead: run the
  first line of `scc-singularity --scc-preview exec <img> <cmd> <args>` yourself, with each
  argument pre-quoted (`printf '%q'`). Checked on a real image: `false` through
  `scc-singularity exec` returns 0, through the preview line it returns 1; arguments with
  spaces survive only the pre-quoted preview form. The same blind spot applies to a
  `test.qsub` that checks `$?` around the container — it passes whatever happens, so prove
  the check can fail before trusting it.
- **Extract the license from inside the image** when upstream ships no separate copy.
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

This file documents what those don't say: which nodes allow `--fakeroot`, where each
artifact belongs in the package dir, the mandatory cleanup, and the Ubuntu-base gotchas.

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
| `bu-rcs/software_installation` wiki → `Installing-a-module-inside-of-a-Singularity-container` | **The authoritative 380-line RCS procedure**, linked from every generated `notes.txt`. ⚠️ private — read it with the `gh` recipe in [finding-prior-installs.md](../skills/scc-install-from-source/references/finding-prior-installs.md) |
| <https://pkgs.org/> | Finding Ubuntu package names for `%post` |
| <https://www.bu.edu/tech/support/research/software-and-programming/containers/> | Why Singularity was chosen for the SCC |
| <https://www.bu.edu/tech/support/research/software-and-programming/containers/singularity/> | `scc-singularity` usage, binds, `--nolocal`, `myshell` |
| <https://www.bu.edu/tech/support/research/software-and-programming/containers/singularity/building/> | **The `scc-i01`/`scc-i02` build nodes and `--fakeroot`** |
| <https://www.bu.edu/tech/support/research/software-and-programming/containers/scc-centos7> | The CentOS 7 container, used where Alma 8 changes results (e.g. FreeSurfer) |
| <https://docs.sylabs.io/guides/latest/user-guide/build_a_container.html> | Definition-file reference, as cited by BU |
| <https://docs.sylabs.io/guides/latest/user-guide/> | SingularityCE user guide — definition files, `--fakeroot`, sandbox workflow, bind semantics |
| <https://singularityhub.github.io/singularity-cli/> | `spython`, for converting a Dockerfile to a definition file |
| <https://www.bu.edu/tech/support/research/system-usage/running-jobs/process-reaper/> | GPU reapers: `$CUDA_VISIBLE_DEVICES` enforcement and the 2-hour idle-GPU rule, both of which apply to containers run with `--nv` |
