#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib.sh
. "$here/lib.sh"
root=$(cd "$here/../.." && pwd)
cd "$root"

hits=$(grep -rln 'local\.nachtlicht' Sources scripts Resources 2>/dev/null || true)
while IFS= read -r f; do
    [ -n "$f" ] || continue
    case "$f" in
        scripts/migrate-config.sh | scripts/pkg/* | scripts/tests/*) ;;
        *) fail "old bundle ID in $f" ;;
    esac
done <<EOF2
$hits
EOF2

assert_file LICENSE
assert_eq "MIT License" "$(head -n 1 LICENSE)" "LICENSE first line"
grep -q 'Copyright (c) 2026 Robert von Massow' LICENSE || fail "LICENSE copyright line"
