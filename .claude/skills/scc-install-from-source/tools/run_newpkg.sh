#!/bin/bash -l
# Parse module_input.yaml and feed values to newpkg in prompt order.
# Usage: bash run_newpkg.sh /absolute/path/to/module_input.yaml
#
# Pass an absolute path — the script cd's to /share/pkg.8 before parsing,
# so a relative path resolves against /share/pkg.8 and fails.

YAML="${1:-module_input.yaml}"
[ -f "$YAML" ] || { echo "Error: $YAML not found"; exit 1; }

parse() { grep "^$1:" "$YAML" | sed 's/^[^:]*:[[:space:]]*//' | tr -d '"'; }

module load newpkg
cd /share/pkg.8    # newpkg bakes $PWD into the generated paths

{ parse module_name; parse version; parse category; parse short_description;
  parse prereqs; parse url; parse keywords; } | newpkg
