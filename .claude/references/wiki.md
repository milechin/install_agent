# The RCS installation wiki

What this covers: how to read the `bu-rcs/software_installation` wiki, and which wiki page
answers which question. Where a topic is documented on the wiki, the references in this
directory point here instead of repeating it, so the wiki is the single copy.

## Reading the wiki

The wiki is a **private** repo. The agent reads a local clone, never the network:

```bash
./scripts/wiki-sync.sh info      # local commit and date; no network, no token
./scripts/wiki-sync.sh status    # exit 1 when the clone is behind the remote
```

The clone is `$WIKI_DIR` (default `/projectnb/dvm-rcs/projects/git/software_installation.wiki`);
each page is a Markdown file named after the page, for example
`$WIKI_DIR/Writing-Software-Tests.md`. A human refreshes the clone with
`./scripts/wiki-sync.sh update --as-me` from an interactive terminal; the agent never does.

**If `info` reports no clone, stop and tell the user.** The references no longer carry the
procedures listed below, so work that depends on them cannot continue from memory.

Page names that contain `:`, `(`, `)` or `"` need quoting in a shell:
`"$WIKI_DIR/Basics:-How-to-Install-a-Software-Module-(Basics).md"`.

## Which page answers what

| Question | Wiki page (file under `$WIKI_DIR`) |
|---|---|
| How a request is handled: what to check before installing, when not to install centrally, the spreadsheet and ticket steps | `Basics:-Handling-the-Installation-Request.md` |
| The install steps: `newpkg`, the package folder layout, `notes.txt` variables, building, permissions, man pages, modulefile edits, `module_check`, test load, publishing | `Basics:-How-to-Install-a-Software-Module-(Basics).md` |
| Writing `test.qsub`: the rules, the helper scripts and readmes in `test/doc`, running the test by hand, `test_module.sh`, what PkgAutoTest checks | `Writing-Software-Tests.md` |
| Building with CMake, and troubleshooting a failed build | `Building-Software-With-CMake.md` |
| Building with GNU configure, and troubleshooting a failed build | `Building-Software-With-Gnu-"configure".md` |
| Module trees (`/share/pkg.8`, `/share/pkg.7`, `/share/module.8`), categories, `MODULEPATH`, `SCC_<PKG>_*` variables, modulefile structure | `Lmod-and-the-SCC-Module-Tree.md` |
| The site Lmod functions (`get_java_opt`, `detect_simd`, `detect_comp_cap`, `is_ondemand`) and Lua tips | `Lua-Module-Tricks.md` |
| Singularity containers (the wiki links BU's own container pages as the ground truth) | `Installing-a-module-inside-of-a-Singularity-container.md` |
| R packages installed into an R module | `Installing-R-Packages.md` |
| Perl modules, CPAN configuration | `Perl.md` |
| Python software, conda environments, wrapper scripts | `Python-Software.md` |
| MATLAB-based software | `Installing-Matlab-based-software.md` |
| Modules installed in a project space | `Module-Installs-Into-Project-Spaces.md` |

Pages not listed here (Spack, `Module-Testing---Alma8`, `Specialty-Pages`, the software
availability page) have not been reviewed against the cluster. Treat them as
unverified.

## What the wiki does not cover

These are still documented in this directory: scheduler and job behaviour
([sge-job-settings.md](sge-job-settings.md), [job-failures.md](job-failures.md)), GPUs and
CUDA, MPI and OpenMP, deriving dependencies from upstream recipes, searching prior
installs, and the scripted `newpkg` interface.

## Ask the tool

| Question | Command |
|---|---|
| Is the clone present, and how old? | `./scripts/wiki-sync.sh info` |
| Is it behind the remote? | `./scripts/wiki-sync.sh status` (exit 1 = behind; needs the token file) |
| Which pages changed in the last update? | `git -C "$WIKI_DIR" log --stat -5` |
| Where does a term appear? | `grep -il <term> "$WIKI_DIR"/*.md` |
