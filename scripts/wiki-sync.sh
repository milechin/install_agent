#!/usr/bin/env bash
# wiki-sync.sh — keep a local, read-only clone of the bu-rcs/software_installation wiki
# and report whether it is out of date.
#
#   wiki-sync.sh info     local commit hash/date only (no token, no network)
#   wiki-sync.sh status   compare local HEAD with the remote HEAD (git ls-remote)
#   wiki-sync.sh update   clone if missing, else fast-forward; list the pages that changed;
#                         then rebuild the index
#   wiki-sync.sh index    rebuild $INDEX_FILE: every page's title and headings, from the clone
#   wiki-sync.sh index --check   exit 0 if the index matches the clone, 1 if stale or missing
#
# Add --as-me to status/update to authenticate with YOUR stored git login instead of the token
# file. It refuses to run without a terminal, so it is meant for you, not for the agent.
#
# Exit codes:  0 ok / up to date    1 clone is BEHIND the remote
#              2 not cloned yet     3 error (token, network, 403/404)
#
# Token (required; the wiki is private): a fine-grained PAT (bu-rcs/software_installation, Contents: Read-only) read from
# $WIKI_TOKEN_FILE (default ~/.config/install_agent/wiki-token, mode 600). It is never an
# argument, never printed, and never written to .git/config: git receives it through
# GIT_CONFIG_* environment variables only.
#
# Scope: writes only inside $WIKI_DIR (the index defaults to $WIKI_DIR/.wiki-index.md) and to $INDEX_FILE.
# Never writes into the plugin directory, so a shared read-only install works. Never pushes, resets, or deletes.

set -u

WIKI_URL="${WIKI_URL:-https://github.com/bu-rcs/software_installation.wiki.git}"
WIKI_DIR="${WIKI_DIR:-$PWD/wiki}"   # default: ./wiki in the directory you run from (set WIKI_DIR to pin it elsewhere)
WIKI_TOKEN_FILE="${WIKI_TOKEN_FILE:-$HOME/.config/install_agent/wiki-token}"
STALE_DAYS="${STALE_DAYS:-30}"
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INDEX_FILE="${INDEX_FILE:-${WIKI_DIR%/}/.wiki-index.md}"   # inside the clone: one read-only bind covers both; the plugin dir is never written

die() { echo "wiki-sync: $*" >&2; exit 3; }

usage() { sed -n '2,24p' "$0" | sed 's/^# \{0,1\}//'; exit "${1:-3}"; }

cloned() { [ -d "$WIKI_DIR/.git" ]; }

# Load the token into git's environment (never into argv).
AUTH=token
for a in "${@:2}"; do
    case "$a" in
        --as-me) AUTH=me ;;
        --check) ;;
        *) echo "wiki-sync: unknown option: $a" >&2; exit 3 ;;
    esac
done

load_token() {
    if [ "$AUTH" = me ]; then
        [ -t 0 ] && [ -t 1 ] || die "--as-me needs an interactive terminal; run it yourself, not via the agent"
        return 0
    fi
    export GIT_TERMINAL_PROMPT=0
    [ -r "$WIKI_TOKEN_FILE" ] || die "token file not readable: $WIKI_TOKEN_FILE (the wiki is private; see header)"
    local mode
    mode=$(stat -c %a "$WIKI_TOKEN_FILE")
    case "$mode" in
        600|400) ;;
        *) die "token file mode is $mode; run: chmod 600 $WIKI_TOKEN_FILE" ;;
    esac
    local tok b64
    tok=$(tr -d '[:space:]' < "$WIKI_TOKEN_FILE")
    [ -n "$tok" ] || die "token file is empty: $WIKI_TOKEN_FILE"
    b64=$(printf 'x-access-token:%s' "$tok" | base64 -w0)
    export GIT_CONFIG_COUNT=1
    export GIT_CONFIG_KEY_0=http.extraHeader
    export GIT_CONFIG_VALUE_0="Authorization: Basic $b64"
    unset tok b64
}

# Network git runs with no ambient credentials (stored logins, ~/.netrc, askpass helpers,
# global config), so only the token above can authenticate. Local git commands are unaffected.
ISO_HOME=$(mktemp -d) || die "mktemp failed"
trap 'rm -rf "$ISO_HOME"' EXIT
isolated_git() {
    if [ "$AUTH" = me ]; then git "$@"; return; fi
    env -u GIT_ASKPASS -u SSH_ASKPASS HOME="$ISO_HOME" GIT_CONFIG_NOSYSTEM=1 \
        GIT_CONFIG_GLOBAL=/dev/null git -c credential.helper= "$@"
}

# Run a git network command; on failure explain the likely causes without echoing secrets.
net_git() {
    local out rc
    out=$(isolated_git "$@" 2>&1); rc=$?
    if [ $rc -ne 0 ]; then
        echo "wiki-sync: git ${*:1:3} failed (exit $rc)" >&2
        echo "$out" | sed -E 's#(Authorization: [A-Za-z]+ )[^ ]+#\1***#' >&2
        cat >&2 <<'EOF'
wiki-sync: likely causes:
  - 401/403: token expired, wrong scope, or the bu-rcs org has not approved fine-grained tokens
  - 404:     token cannot see the repo, or the wiki has no pages yet (no .wiki.git exists)
  - network: this node cannot reach github.com
  - If Contents:Read cannot read wikis, a classic token with 'repo' scope is the fallback.
EOF
        return 3
    fi
    printf '%s\n' "$out"
}

local_head() { git -C "$WIKI_DIR" rev-parse HEAD; }

# Build the index from the clone: one section per page with its title and every heading,
# in file order, each with its GitHub anchor. Code fences are skipped, and the bold
# numbered lines the Basics page uses for its steps ("**4. Create a package folder.**")
# are listed as headings. Deterministic: the same clone always gives the same file.
build_index() {
    cloned || die "not cloned: $WIKI_DIR"
    local head date f name title
    # Keep the generated file out of the clone's `git status` (a dotfile, so the *.md globs skip it).
    if [ "$INDEX_FILE" = "${WIKI_DIR%/}/.wiki-index.md" ]; then
        grep -qxF '/.wiki-index.md*' "$WIKI_DIR/.git/info/exclude" 2>/dev/null \
            || echo '/.wiki-index.md*' >> "$WIKI_DIR/.git/info/exclude" 2>/dev/null || true
    fi
    head=$(local_head); date=$(git -C "$WIKI_DIR" log -1 --format=%cd --date=short)
    mkdir -p "$(dirname "$INDEX_FILE")" || die "cannot create $(dirname "$INDEX_FILE")"
    {
        echo "# Wiki index"
        echo
        echo "Generated by \`scripts/wiki-sync.sh index\`. Do not edit; it is rebuilt when the wiki is updated."
        echo "Wiki commit: ${head} (${date}). Pages are the files under \`\$WIKI_DIR\`; each entry is the page title,"
        echo "then its headings with the anchor to link to."
        echo
        for f in "$WIKI_DIR"/*.md; do
            name=$(basename "$f" .md)
            title=$(printf '%s' "$name" | sed 's/---/ - /g; s/-/ /g')
            printf '## %s\n\nFile: `%s.md`\n\n' "$title" "$name"
            awk '
                /^```/ { fence = !fence; next }
                fence  { next }
                /^#+ / || /^\*\*[0-9]+\.[^*]*\*\*[ \t]*$/ || /^\*\*[0-9]+\.\*\* / {
                    line = $0
                    if (line ~ /^#/) {
                        match(line, /^#+/); lvl = RLENGTH
                        text = substr(line, lvl + 2)
                    } else {
                        lvl = 2; text = line; gsub(/\*\*/, "", text); sub(/^[ \t]+/, "", text)
                    }
                    gsub(/[ \t]+$/, "", text)
                    gsub(/\]\([^)]*\)/, "", text); gsub(/\[/, "", text)   # [label](url) -> label
                    if (length(text) > 90) text = substr(text, 1, 87) "..."
                    slug = tolower(text)
                    gsub(/`/, "", slug)
                    gsub(/[^a-z0-9 _-]/, "", slug)
                    gsub(/ /, "-", slug)
                    if (line ~ /^#/) {
                        n = seen[slug]++
                        anchor = (n ? slug "-" n : slug)
                        printf "%*s- %s (#%s)\n", (lvl > 2 ? lvl - 2 : 0) * 2, "", text, anchor
                    } else {
                        printf "%*s- %s\n", (lvl > 2 ? lvl - 2 : 0) * 2, "", text
                    }
                }
            ' "$f"
            echo
        done
    } > "$INDEX_FILE.tmp" && mv "$INDEX_FILE.tmp" "$INDEX_FILE" || die "cannot write $INDEX_FILE"
    echo "INDEX $INDEX_FILE (wiki ${head:0:7}, $(grep -c '^## ' "$INDEX_FILE") pages)"
}

index_state() {
    [ -f "$INDEX_FILE" ] || { echo missing; return; }
    if grep -q "^Wiki commit: $(local_head) " "$INDEX_FILE"; then echo current; else echo stale; fi
}

cmd_index() {
    cloned || { echo "NOT CLONED ($WIKI_DIR)"; exit 2; }
    if [ "${2:-}" = "--check" ]; then
        local s; s=$(index_state)
        echo "index: $s ($INDEX_FILE)"
        [ "$s" = current ] && exit 0 || exit 1
    fi
    build_index
}

cmd_info() {
    cloned || { echo "NOT CLONED ($WIKI_DIR)"; exit 2; }
    git -C "$WIKI_DIR" log -1 --format='wiki commit %h, committed %cd' --date=short
    local fh="$WIKI_DIR/.git/FETCH_HEAD" now mt
    [ -e "$fh" ] || fh="$WIKI_DIR/.git/HEAD"   # fresh clone: HEAD mtime = clone time
    if [ -e "$fh" ]; then
        now=$(date +%s); mt=$(stat -c %Y "$fh")
        echo "last fetched $(( (now - mt) / 86400 )) day(s) ago"
    else
        echo "last fetched: unknown"
    fi
    echo "index: $(index_state) ($INDEX_FILE)"
}

cmd_status() {
    cloned || { echo "NOT CLONED ($WIKI_DIR)"; exit 2; }
    load_token
    local remote local_h out
    out=$(net_git ls-remote "$WIKI_URL" HEAD) || exit 3
    remote=$(printf '%s\n' "$out" | awk 'NR==1{print $1}')
    [ -n "$remote" ] || die "remote returned no HEAD (empty wiki?)"
    local_h=$(local_head)
    if [ "$remote" = "$local_h" ]; then
        echo "UP-TO-DATE (${local_h:0:7})"
        exit 0
    fi
    echo "BEHIND (local ${local_h:0:7}, remote ${remote:0:7}) — run: $0 update"
    exit 1
}

cmd_update() {
    load_token
    if ! cloned; then
        [ -e "$WIKI_DIR" ] && die "$WIKI_DIR exists but is not a git clone; refusing to touch it"
        mkdir -p "$(dirname "$WIKI_DIR")" || die "cannot create parent of $WIKI_DIR"
        net_git clone --quiet "$WIKI_URL" "$WIKI_DIR" >/dev/null || exit 3
        echo "CLONED $(local_head | cut -c1-7) -> $WIKI_DIR"
        build_index
        exit 0
    fi
    local old new
    old=$(local_head)
    net_git -C "$WIKI_DIR" fetch --quiet origin >/dev/null || exit 3
    git -C "$WIKI_DIR" merge --ff-only --quiet FETCH_HEAD >/dev/null 2>&1 \
        || die "cannot fast-forward (local changes or diverged history); resolve by hand in $WIKI_DIR"
    new=$(local_head)
    if [ "$old" = "$new" ]; then
        echo "UP-TO-DATE (${new:0:7}); nothing changed"
        [ "$(index_state)" = current ] || build_index
        exit 0
    fi
    echo "UPDATED ${old:0:7} -> ${new:0:7}; pages changed:"
    git -C "$WIKI_DIR" log --stat --format='  %h %cd %s' --date=short "$old..$new"
    build_index
    exit 0
}

case "${1:-}" in
    info)   cmd_info ;;
    status) cmd_status ;;
    update) cmd_update ;;
    index)  cmd_index "$@" ;;
    -h|--help|help) usage 0 ;;
    *) usage 3 ;;
esac
