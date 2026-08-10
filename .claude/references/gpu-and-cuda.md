# GPUs and CUDA

What this covers: the GPU hardware, how a job is granted a GPU, how the scheduler and
drivers constrain what runs, and GPUs inside containers. **General SCC facts**; the CUDA
architecture-flag convention is flagged as convention.

Read this whenever GPUs are involved — running, debugging or building.

## The hardware

**`qgpus` is the authoritative inventory** — run it rather than trusting any list. `qgpus -v`
is more detailed. Expect it to report substantially more models than BU's public GPU page
documents (Tesla, RTX and Titan generations alongside the datacentre cards).

Compute capability is a fixed property of a GPU model, so this table does not go stale even
as the fleet changes. Needed for `-l gpu_c=` and for CUDA arch flags:

| Model | Compute capability | Memory |
|---|---|---|
| K40m | 3.5 | — |
| P100 | 6.0 | 16 GB |
| A100 | 8.0 | 80 GB |
| A40 | 8.6 | 48 GB |
| A6000 | 8.6 | — |
| H200 | 9.0 | 144 GB |

CUDA is a module spanning many releases — `module avail cuda` for the list.

## Getting a GPU

Request flags are part of the general resource-option table in
[sge-job-settings.md](sge-job-settings.md): `-l gpus=<N>`, `-l gpu_c=<x.y>`,
`-l gpu_type=<MODEL>`, `-l gpu_memory=<N>G`.

```bash
qrsh -P <project> -l gpus=1 -l gpu_c=6.0 -pe omp 4
```

Per-user ceilings are roughly **2 shared GPUs and 4 `-pub` GPUs**, configured in
`qconf -srqs`. `qhost -F` shows currently free resources per host; `qconf -se <host>` shows
a node's total definition regardless of availability.

RCS's troubleshooting wiki names overly specific requests — a rare model, or several GPUs at
once — as a recurring reason a job waits, because wait time scales inversely with the number
of matching nodes. See the queue-matching notes in
[troubleshooting.md](troubleshooting.md).

## $CUDA_VISIBLE_DEVICES

A job's assigned GPUs are listed in `$CUDA_VISIBLE_DEVICES`.

- **Do not override it manually**, and never touch a GPU outside it. This is actively
  enforced — see the GPU reapers in [troubleshooting.md](troubleshooting.md).
- A modulefile or wrapper should read it rather than enumerating devices itself.
- `scc-singularity` forwards it into containers automatically.

## Exclusive-process mode

GPUs are configured in **exclusive-process mode**: only one program can use a GPU at a time.
Two ways to let several programs share one:

- **Shared compute mode** — add `-v COMPUTE_MODE=Default` to `qsub` or OnDemand. This is the
  recommended route, and it **does not work with `qrsh`**, which accepts no `-v`.
- **NVIDIA Multi-Process Server (MPS)** — the user launches `nvidia-cuda-mps-control -d`,
  which grabs the GPU and multiplexes access. Running more than one MPS job per node
  requires a per-job pipe directory (`CUDA_MPS_PIPE_DIRECTORY=$TMPDIR/.mps/pipe`) and
  `CUDA_VISIBLE_DEVICES` set to the GPU **UUID** rather than an index.

## Building CUDA software

Two hard constraints:

- **A build that links `libcuda.so` must run on a node that has a GPU.** The driver library
  is not present otherwise. `berkeleygw/4.0`'s notes state this explicitly for its GPU
  build.
- **`nvidia-hpc` is the current NVIDIA compiler module**, preferred over the legacy `pgi`.
  Match the MPI module to it — the `openmpi/<ver>_nvidia-<release>` build. See
  [lmod.md](lmod.md) and [mpi-and-openmp.md](mpi-and-openmp.md).

**Convention (not a system fact):** give CUDA an **explicit architecture list** rather than
letting it detect the build host, because the cluster is heterogeneous:

```
-DCMAKE_CUDA_ARCHITECTURES="60;70;80;90"     # cmake
-gpu=ccall                                   # NVHPC — all capabilities, plus PTX
```

`-gpu=ccall` also emits PTX for forward compatibility. Rationale and the rest of the
architecture-flag practice: [rcs-conventions.md](../skills/scc-install-from-source/references/rcs-conventions.md).

A minority of installs use CUDA; find them with the recipes in [finding-prior-installs.md](../skills/scc-install-from-source/references/finding-prior-installs.md).

## Detecting GPU capability from a modulefile

Lmod on the SCC provides `detect_comp_cap()`, which returns the node's compute capability as
a float (or `-1.0` when there is no GPU) by querying `nvidia-smi`. Use it to refuse loading
on an inadequate node, or to select an alternate install prefix. Full signature and the
other site functions: [lmod.md](lmod.md).

Real thresholds this matters for: TensorFlow up to 2.1.0 required CC ≥ 3.5; PyTorch up to
1.7.0 required CC ≥ 6.0.

## GPUs in containers

`--nv` binds the host NVIDIA driver stack into the container. **`scc-singularity` adds it
automatically** when `/dev/nvidia?` is present, so it only needs passing explicitly when
invoking `singularity` directly.

A container needing a CUDA library shipped *inside* the image rather than provided by the
driver may still need its path injected, because the container does not inherit the host
`LD_LIBRARY_PATH`:

```bash
export SINGULARITYENV_LD_LIBRARY_PATH=/usr/local/nvidia/lib:/usr/local/nvidia/lib64:/usr/local/lib/python3.8/dist-packages/nvidia/cublas/lib
```

For GPU-accelerated 3D rendering the image needs VirtualGL, and `scc-singularity` forwards
`VGL_DISPLAY` so a `%runscript` can branch on it. Both are covered in
[containers-singularity.md](containers-singularity.md).

## Multi-GPU communication

Distributed frameworks using NCCL can hang depending on which GPUs were assigned and how
they sit on the PCIe topology. Two environment variables narrow it down:

```bash
export NCCL_P2P_LEVEL=LOC      # disable direct GPU-GPU transfers; route via the CPU
export NCCL_P2P_LEVEL=SYS      # allow P2P across sockets
export NCCL_DEBUG=INFO
export NCCL_DEBUG_FILE=nccl_debug.txt
```

`CUDA_ERROR_ECC_UNCORRECTABLE` is a hardware fault, not a build problem: once an
uncorrectable ECC error occurs the GPU is unusable until an administrator clears it and
resets the device. The ECC event is logged to `/var/log/messages`; the failures themselves
are not logged.

## When installing software

Task-specific notes for the install workflow — the facts above stand on their own.

- **Build on a GPU node** whenever the package links `libcuda.so`; the driver library is
  absent elsewhere.
- **Give CUDA an explicit architecture list** rather than letting it detect the build host —
  convention and rationale in [rcs-conventions.md](../skills/scc-install-from-source/references/rcs-conventions.md).
- **Match the MPI module** to `nvidia-hpc` when building GPU-aware MPI code. See
  [mpi-and-openmp.md](mpi-and-openmp.md).
- **A modulefile can refuse an inadequate node** with `detect_comp_cap()` — useful when the
  framework has a minimum compute capability.
- Find precedents with the CUDA recipe in
  [finding-prior-installs.md](../skills/scc-install-from-source/references/finding-prior-installs.md).

## Ask the tool

| Question | Command |
|---|---|
| What GPUs exist and which are free? | **`qgpus`, `qgpus -v`** |
| What GPU resources can I request? | `qconf -sc \| grep gpu` |
| What is this node's compute capability? | `nvidia-smi --query-gpu=compute_cap --format=csv` |
| Which GPUs am I allowed to use? | `echo $CUDA_VISIBLE_DEVICES` |
| Which CUDA versions are installed? | `module avail cuda` |

This file documents what those don't say: that GPUs are in exclusive-process mode and how to
share one, that a `libcuda.so` link requires building on a GPU node, the CUDA arch-flag
convention, and the GPU reapers.

## Verify these facts

```bash
qgpus                                   # live inventory and availability
qgpus -v
module avail cuda; module avail nvidia-hpc
qconf -srqs | grep -i gpu               # per-user GPU limits
qhost -F | head                         # free resources per host
echo "${CUDA_VISIBLE_DEVICES:-unset}"
# compute capability of the node you are on — prints "no GPU here" off a GPU node
nvidia-smi --query-gpu=compute_cap --format=csv 2>/dev/null || echo "no GPU here"
grep -n 'sandbox_registration' $LMOD_PKG/libexec/SitePackage.lua
grep -lIiE 'module load cuda|--nv ' /share/pkg.8/*/*/notes.txt | wc -l
```

## Further reading

| Page | Covers |
|---|---|
| <https://www.bu.edu/tech/support/research/software-and-programming/gpu-computing/> | GPU models, compute capabilities, request flags, `CUDA_VISIBLE_DEVICES` |
| <https://www.bu.edu/tech/support/research/software-and-programming/gpu-computing/cuda-c/> | CUDA C/C++ on the SCC |
| <https://www.bu.edu/tech/support/research/software-and-programming/gpu-computing/openacc-c/> | OpenACC |
| <https://docs.nvidia.com/deploy/mps/index.html> | Multi-Process Server |
| <https://www.bu.edu/tech/support/research/system-usage/running-jobs/process-reaper/> | The GPU reapers |
| `bu-rcs/SCC-Job-Troubleshooting` wiki → `GPU-Issues` | Idle-GPU reaper queues, MPS recipe, NCCL settings, ECC errors. ⚠️ private — see the `gh` recipe in [finding-prior-installs.md](../skills/scc-install-from-source/references/finding-prior-installs.md) |
