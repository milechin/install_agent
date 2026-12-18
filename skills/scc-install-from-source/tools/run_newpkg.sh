#!/bin/bash -l
# Parse module_input.yaml and feed values to newpkg in prompt order.
# Usage: bash run_newpkg.sh /absolute/path/to/module_input.yaml
#
# Pass an absolute path — the script cd's to the package root before parsing,
# so a relative path resolves against that root and fails.
#
# PKG_ROOT (default /share/pkg.8) is where newpkg runs. Set it to
# $SANDBOX/pkg.8 for a practice run. newpkg warns "We are not in /share/pkg.8.
# Continue?" before its first prompt when run anywhere else, so the script feeds
# a leading "y" in that case; without it every later answer shifts by one line.
#
# Keywords: a piped value REPLACES newpkg's default (which would have prepended
# the OS tag and category). Put "alma8, <category>, ..." in the yaml keywords.
#
# Categories not in newpkg's 12-item list (e.g. "rcstools") are automatically
# substituted with "utilities" when feeding newpkg, then patched back in the
# generated modulefile.lua afterward.

YAML="${1:-module_input.yaml}"
[ -f "$YAML" ] || { echo "Error: $YAML not found"; exit 1; }

PKG_ROOT="${PKG_ROOT:-/share/pkg.8}"
[ -d "$PKG_ROOT" ] || { echo "Error: PKG_ROOT $PKG_ROOT is not a directory"; exit 1; }

parse() { grep "^$1:" "$YAML" | sed 's/^[^:]*:[[:space:]]*//' | tr -d '"'; }

# newpkg's accepted category list
NEWPKG_CATEGORIES="programming libraries statistics math-eng bioinformatics chemistry gis imaging visualization utilities hadoop machine-learning"

CATEGORY=$(parse category)
if echo "$NEWPKG_CATEGORIES" | grep -qw "$CATEGORY"; then
    NEWPKG_CATEGORY="$CATEGORY"
else
    echo "Note: category '$CATEGORY' not accepted by newpkg; scaffolding with 'utilities', will patch modulefile afterward."
    NEWPKG_CATEGORY="utilities"
fi

PKG=$(parse module_name)
VER=$(parse version)

case "$(parse keywords)" in
    *alma8*) ;;
    *) echo "Warning: keywords lack 'alma8'; a piped value replaces newpkg's default, so add it (and the category) to the yaml." ;;
esac

module load newpkg
cd "$PKG_ROOT" || exit 1    # newpkg bakes $PWD into the generated paths

{ [ "$PWD" != "/share/pkg.8" ] && echo y    # answers newpkg's "not in /share/pkg.8" prompt
  parse module_name; parse version; echo "$NEWPKG_CATEGORY"; parse short_description;
  parse prereqs; parse url; parse keywords; } | newpkg

# Patch the modulefile back to the real category if we substituted
if [ "$NEWPKG_CATEGORY" != "$CATEGORY" ]; then
    MODULEFILE="${PKG_ROOT}/${PKG}/${VER}/modulefile.lua"
    if [ -f "$MODULEFILE" ]; then
        sed -i "s/whatis(\"Categories:[[:space:]]*${NEWPKG_CATEGORY}\")/whatis(\"Categories:   ${CATEGORY}\")/" "$MODULEFILE"
        echo "Patched modulefile: Categories set to '$CATEGORY'."
    else
        echo "Warning: modulefile not found at $MODULEFILE — patch it manually."
    fi
fi
