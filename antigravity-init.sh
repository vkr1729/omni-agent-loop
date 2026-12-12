#!/usr/bin/env bash

set -euo pipefail

project_dir="${1:-$(pwd)}"
template_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [ ! -d "$project_dir" ]; then
    mkdir -p "$project_dir"
fi

for instruction_file in CLAUDE.md GEMINI.md; do
    if [ ! -e "$project_dir/$instruction_file" ]; then
        cp "$template_dir/$instruction_file" "$project_dir/$instruction_file"
        printf 'Created %s\n' "$project_dir/$instruction_file"
    else
        printf 'Preserved existing %s\n' "$project_dir/$instruction_file"
    fi
done

printf 'Initialized without role routing, plans, review loops, or auto-fix scaffolding.\n'
