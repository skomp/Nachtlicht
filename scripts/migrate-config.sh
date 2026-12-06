#!/usr/bin/env bash
# Copies the sandboxed standard app's config from the old container
# (local.nachtlicht.app) to the new one (io.github.skomp.nachtlicht).
# Never overwrites. Extended is unsandboxed and needs no migration.
set -euo pipefail

usage() {
    cat <<'USAGE'
usage: migrate-config.sh [--dry-run]

Copy config.json from the old Nachtlicht container (local.nachtlicht.app)
to the new one (io.github.skomp.nachtlicht). Launch the new Nachtlicht once
first so the system creates its container. An existing new config is never
overwritten.

  --dry-run   Show what would be copied; write nothing.
  -h, --help  Show this help.
USAGE
}

dry=0
case "${1:-}" in
    "") ;;
    --dry-run) dry=1 ;;
    -h | --help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
esac
if [ "$#" -gt 1 ]; then usage >&2; exit 2; fi

tail_path="Library/Application Support/Nachtlicht"
old_dir="$HOME/Library/Containers/local.nachtlicht.app/Data/$tail_path"
new_container="$HOME/Library/Containers/io.github.skomp.nachtlicht"
new_dir="$new_container/Data/$tail_path"

if [ ! -f "$old_dir/config.json" ]; then
    echo "Nothing to migrate: no config at $old_dir/config.json"
    exit 0
fi
if [ -e "$new_dir/config.json" ]; then
    echo "New config already exists, left unchanged: $new_dir/config.json"
    exit 0
fi
if [ ! -d "$new_container/Data" ]; then
    echo "The new container does not exist yet. Launch the new Nachtlicht once, quit it, then run this script again." >&2
    exit 1
fi
if [ "$dry" -eq 1 ]; then
    echo "Would copy $old_dir/config.json to $new_dir/config.json"
    exit 0
fi

if ! { mkdir -p "$new_dir" && cp -p "$old_dir/config.json" "$new_dir/config.json"; }; then
    echo "Copy failed. Terminal may need permission to access other apps' data (System Settings > Privacy & Security)." >&2
    exit 1
fi
echo "Copied $old_dir/config.json to $new_dir/config.json"
