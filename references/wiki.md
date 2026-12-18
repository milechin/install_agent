# The RCS installation wiki

What this covers: how to read the `bu-rcs/software_installation` wiki and find the page
that answers a question. Where a topic is documented on the wiki, the references in this
directory say so and send the reader here, so the wiki is the single copy.

`<plugin-root>` below is the plugin directory (the one holding `scripts/` and `references/`; `SKILL.md`
spells out its path for the session).

## Reading the wiki

The wiki is a **private** repo. The agent reads a local clone, never the network:

```bash
<plugin-root>/scripts/wiki-sync.sh info      # local commit and date; no network, no token
<plugin-root>/scripts/wiki-sync.sh status    # exit 1 when the clone is behind the remote
```

The clone is `$WIKI_DIR` (default `wiki` in the directory the session started in; `wiki-sync.sh info` prints the path in use);
each page is a Markdown file named after the page, for example
`$WIKI_DIR/<Page-Name>.md`. A human refreshes the clone with
`<plugin-root>/scripts/wiki-sync.sh update --as-me` from an interactive terminal; the agent never does.

**If `info` reports no clone, stop and tell the user.** The references no longer carry the
procedures the wiki documents, so work that depends on them cannot continue from memory.

Page file names can contain `:`, `(`, `)` or `"`, so quote them in a shell:
`"$WIKI_DIR/<Page-Name>.md"`.

## Finding the right page

`<plugin-root>/scripts/wiki-sync.sh index` writes `$WIKI_DIR/.wiki-index.md` (inside the clone, never in the plugin;
`wiki-sync.sh info` prints its path on the `index:` line) from the clone: every
page's title and every heading, each with its anchor. The file is generated, not tracked,
and is rebuilt by `update`. Check it before relying on it. It is written by a human on the host:
when the clone is read-only (a sandbox), `index` fails, so say so and tell the user to rebuild it:

```bash
<plugin-root>/scripts/wiki-sync.sh index --check     # exit 0 current, 1 stale or missing
<plugin-root>/scripts/wiki-sync.sh index             # rebuild it from the clone
```

Read the index, pick the page and section whose headings match the question, then open
that page from `$WIKI_DIR`. Nothing in the references names a wiki page or section, so a
renamed or reorganised wiki cannot leave a stale pointer behind.

## What the wiki does not cover

These are still documented in this directory: scheduler and job behaviour
([sge-job-settings.md](sge-job-settings.md), [job-failures.md](job-failures.md)), GPUs and
CUDA, MPI and OpenMP, deriving dependencies from upstream recipes, searching prior
installs, and the scripted `newpkg` interface.

## Ask the tool

| Question | Command |
|---|---|
| Is the clone present, how old, and is the index current? | `<plugin-root>/scripts/wiki-sync.sh info` |
| Is it behind the remote? | `<plugin-root>/scripts/wiki-sync.sh status` (exit 1 = behind; needs the token file) |
| Which pages changed in the last update? | `git -C "$WIKI_DIR" log --stat -5` |
| Where does a term appear? | `grep -il <term> "$WIKI_DIR"/*.md` |
| Which pages have not been reviewed against the cluster? | Not recorded; treat a page you have not seen verified (for example Spack or the older testing page) as unverified. |
