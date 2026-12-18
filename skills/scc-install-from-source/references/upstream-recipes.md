# Upstream build recipes (Spack, conda-forge, bioconda)

What this covers: how to derive a package's **dependency set** from the recipes other
build systems already maintain, and — just as important — what those recipes cannot
tell you. Use this at Step 3, alongside `finding-prior-installs.md`.

Prior art answers *how we build things here*. It does not answer *what this version
needs*, because it was written for an earlier version. These recipes answer the second
question. Neither answers the first well on its own.

## Why this exists — the measured case

A case study of a large C++ library took its module list from the previous version's
`notes.txt` and built cleanly: every expected binary present, smoke test passing, the
same feature list as the production install. Comparing the linkage told a different
story. Against production, the build had:

- **Version drift.** One dependency was inherited at the version the *previous* release
  used, several major versions behind what this release expects. Five sonames differed
  (`libfoo.so.1900` where production had `libfoo.so.2200`). It works today and breaks
  the day the older module is retired.
- **Silent fallback to a system library.** Another dependency was *new* in this release
  and appeared nowhere in the previous version's notes. Without its module the build did
  not fail — it linked the OS copy (`libxml2.so.2`) instead of the managed one
  (`libxml2.so.16`). The module system exists to prevent exactly that coupling, and
  nothing in the build reported it.

Both Spack and conda-forge listed the missed dependency. Either lookup would have caught
it. Neither the build, the smoke test, nor the prior notes ever would have.

## Where the recipes are

**Spack.** One URL, and only one — the packages moved to their own repository, so the
old in-tree path is dead (`spack/spack/develop/var/spack/repos/...` now 404s):

```bash
curl -sfL https://raw.githubusercontent.com/spack/spack-packages/develop/repos/spack_repo/builtin/packages/<pkg>/package.py
```

**conda-forge** — two recipe formats are in use simultaneously during the rattler-build
v1 migration. A 404 on one is not "no recipe"; try both:

```bash
curl -sfL https://raw.githubusercontent.com/conda-forge/<pkg>-feedstock/main/recipe/meta.yaml
curl -sfL https://raw.githubusercontent.com/conda-forge/<pkg>-feedstock/main/recipe/recipe.yaml
```

Verified live: `gdal` ships `recipe.yaml` and 404s on `meta.yaml`; `guile` is the exact
opposite. Neither format is "the old one".

**bioconda** — a different repository, not a conda-forge feedstock, and the one that
matters most for this cluster. Life-sciences packages are largely absent from
conda-forge: `samtools`, `anvio` and `regenie` all 404 there and all resolve here.

```bash
curl -sfL https://raw.githubusercontent.com/bioconda/bioconda-recipes/master/recipes/<pkg>/meta.yaml
```

Package names are lowercase in all three. A 404 from all of them means no recipe
exists — fall back to the project's own build documentation, and say so.

### Prove the fetch worked before believing the search

A grep over a recipe that was never downloaded returns nothing, and nothing looks
exactly like "this package has no such dependency". That is the failure mode of this
whole section: it does not error, it silently answers "no".

It has already happened here. A case study ran

```bash
grep -nE 'muparser|proj|geos|libxml2|...' gdal-conda.yaml 2>/dev/null | head; curl -sfL -o gdal-conda.yaml https://...
```

— grepping the file **before** the `curl` that creates it, with stderr discarded. The
search returned empty, the agent read that as "not a dependency", and the missing
dependency stayed missing. The right source was consulted and the check was still a
no-op.

So: download, **check the file is non-empty**, then search it.

```bash
curl -sfL --max-time 30 -o recipe.yaml "$URL" || { echo "FETCH FAILED: $URL"; }
[ -s recipe.yaml ] && wc -l recipe.yaml || echo "EMPTY — do not treat a grep of this as evidence"
grep -nE 'depends|requirements' -A20 recipe.yaml
```

`curl -f` is what makes a 404 a non-zero exit instead of a file containing the words
"404: Not Found". And do not send the error to `/dev/null` — the error *is* the finding.
An empty result from a recipe you never read tells you nothing; only an empty result
from a recipe you did read is evidence.

## Reading a Spack recipe

The `when=` clause is what makes Spack answer a *version-specific* question, which is
the whole reason to consult it rather than a generic dependency list:

```python
depends_on("libproj@6.3.1:", when="@3.9:")    # only from THIS package's 3.9 onward
depends_on("libgeom@3.8:",   when="+geom")    # only if the geom variant is enabled
depends_on("libxml2",        when="+libxml2")
```

- `when="@X:"` — applies from version X onward. Match it against **your** target version,
  not the newest one in the file.
- `when="+variant"` — an **optional** dependency. These are the dangerous ones: they are
  drivers and features, so their absence subtracts capability instead of breaking the
  build. Decide deliberately which to enable rather than letting availability decide.
- `depends_on("x", type="build")` — needed to compile, not to run. It still needs a
  module at build time, but it does not belong in the modulefile's `prereq`.

conda-forge and bioconda recipes are flatter: `requirements: build/host/run` name the
dependencies without version conditions, so they are the better *checklist* and the
worse *version guide*.

## What these recipes cannot tell you

**They do not give you the version to load on the SCC.** Spack states floors, not
choices. A floor of `@6.3.1:` is satisfied by a stale `9.5.1` exactly as well as by the
`9.7.1` a current build wants — so a recipe lookup alone would **not** have caught the
drift described above. The version still has to come from `module avail` plus upstream's release
notes for the specific version you are installing.

**They are not a download source of record.** A `source_url`, git tag or sha256 lifted
from a recipe is third-party metadata, not the project's own release page. Operating
rule 6 still applies: classify it, name the recipe you took it from, and get the
provenance approved. Prefer confirming the URL against upstream directly.

**They describe a different platform.** conda-forge and bioconda build against their own
toolchain and their own pinned libraries; Spack encodes its own packaging opinions. A
dependency that exists there because of how *they* package it may be satisfied on the SCC
by a module with a different name, by the OS, or not needed at all. Treat the recipe as
a checklist to verify, never as a list to transcribe.

## Release notes and changelogs

A recipe says what the package needs. The changelog says **what changed since the
version we already have** — the only source for that, and the one that catches things
neither prior art nor a recipe mentions.

Worked case: one project's release notes carry a `## New optional dependencies` section
naming a library as *"strongly recommended to be added as a build and runtime
dependency"* for a whole feature area. The published SCC install does not link it, no
module for it exists on the cluster, and its `notes.txt` never mentions it. Neither
prior art nor a recipe would have surfaced that — only the changelog says it.

Note what it does **not** do: that same section was silent about the dependency the
case study in the previous section actually missed. Changelogs and recipes are
complements; neither substitutes for the other.

### Bound the read by what is already installed

Changelogs are huge — an active project's `NEWS.md` runs to five figures of lines — so
an unbounded read is both useless and a context sink. The bound is the version already
on the SCC:

- **A prior version is installed:** read from the target version's entry down to the
  installed version's entry, and stop there. Everything below it is already reflected
  in that install.
- **Nothing is installed:** read the **last three releases**. Enough to see the current
  direction of the project without reading its history.

```bash
grep -nE '^#+ .*([Rr]elease|[0-9]+\.[0-9]+)' NEWS.md | head   # find the heading form FIRST
awk '/^# Proj 4\.5\.0/,/^# Proj 4\.2\.1/' NEWS.md             # then bound: target -> installed
```

On a real 11,041-line changelog that bound returned 1,304 lines — 12% of the file — and
still contained every dependency and build-system change that mattered.

Common filenames, at the release tag rather than the default branch: `NEWS`, `NEWS.md`,
`CHANGES`, `CHANGELOG.md`, `RELEASE_NOTES`, plus `MIGRATION_GUIDE.TXT` where it exists.
GitHub's releases page is the fallback when the repo keeps no file.

### What to pull out, in four buckets

1. **New or changed dependencies** — added, removed, or newly recommended. Optional
   ones matter most: they subtract capability silently instead of failing the build.
2. **Minimum-version bumps** — "now requires CMake ≥ X", "requires PROJ ≥ Y". These
   change which module version you load, and a floor is easy to satisfy accidentally
   with something too old.
3. **Build-system changes** — new configure/CMake options, changed defaults, new
   parallelism or precompiled-header support (e.g. a `USE_PRECOMPILED_HEADERS` or
   embedded-resource option appearing in a release).
4. **Things that belong in `notes.txt` or the modulefile** — a shared-library major
   version bump, new installed binaries, removed or deprecated features. A release
   that bumps its soname and adds new commands changes both the modulefile and what
   Step 8 should test.

**A changelog is not a reason to enable something.** Finding a new build option means
proposing it with a stated benefit for this install and getting it approved like any
other build change — operating rule 1. "The changelog mentions it" is not a
justification, and a build that turns on options nobody asked for is harder to
reproduce, not better.

## Ask the tool

```bash
# does a recipe exist at all, cheaply, before reading it
for u in \
  https://raw.githubusercontent.com/spack/spack-packages/develop/repos/spack_repo/builtin/packages/<pkg>/package.py \
  https://raw.githubusercontent.com/conda-forge/<pkg>-feedstock/main/recipe/meta.yaml \
  https://raw.githubusercontent.com/conda-forge/<pkg>-feedstock/main/recipe/recipe.yaml \
  https://raw.githubusercontent.com/bioconda/bioconda-recipes/master/recipes/<pkg>/meta.yaml ; do
  printf '%s %s\n' "$(curl -sL -o /dev/null -w '%{http_code}' "$u")" "$u"
done

# the target's own build docs remain the primary source
#   INSTALL, README, doc/build*, CMakeLists.txt (find_package lines), configure --help
```

Verify the result the only way that counts — after the build, check what the binary
actually linked against, not what you intended it to link against:

```bash
readelf -d <install>/lib*/lib<pkg>.so* | grep NEEDED
```

An OS library where a module was expected (`libxml2.so.2` rather than `libxml2.so.16`)
is the case study above repeating itself.
