#!/bin/bash -l
# Parse module_input.yaml and feed values to newpkg in prompt order.
# Usage: bash run_newpkg.sh /absolute/path/to/module_input.yaml
#
# Pass an absolute path — the script cd's to /share/pkg.8 before parsing,
# so a relative path resolves against /share/pkg.8 and fails.
#
# Categories not in newpkg's 12-item list (e.g. "rcstools") are automatically
# substituted with "utilities" when feeding newpkg, then patched back in the
# generated modulefile.lua afterward.

YAML="${1:-module_input.yaml}"
[ -f "$YAML" ] || { echo "Error: $YAML not found"; exit 1; }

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

module load newpkg
cd /share/pkg.8    # newpkg bakes $PWD into the generated paths

{ parse module_name; parse version; echo "$NEWPKG_CATEGORY"; parse short_description;
  parse prereqs; parse url; parse keywords; } | newpkg

# Patch the modulefile back to the real category if we substituted
if [ "$NEWPKG_CATEGORY" != "$CATEGORY" ]; then
    MODULEFILE="/share/pkg.8/${PKG}/${VER}/modulefile.lua"
    if [ -f "$MODULEFILE" ]; then
        sed -i "s/whatis(\"Categories:[[:space:]]*${NEWPKG_CATEGORY}\")/whatis(\"Categories:   ${CATEGORY}\")/" "$MODULEFILE"
        echo "Patched modulefile: Categories set to '$CATEGORY'."
    else
        echo "Warning: modulefile not found at $MODULEFILE — patch it manually."
    fi
fi
