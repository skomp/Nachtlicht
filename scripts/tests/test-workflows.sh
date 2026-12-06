#!/usr/bin/env bash
# Static checks of .github/workflows/*.yml (never runs a workflow).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
# shellcheck source=lib.sh
. "$here/lib.sh"

cd "$root"
ruby scripts/tests/check_workflows.rb || fail "workflow checks"
echo "PASS"
