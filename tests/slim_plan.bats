#!/usr/bin/env bats

load helpers/common

setup_file() {
	mole_test_setup_project_root
}

@test "slim structured plan carries app identity, reclaimable bytes, and fingerprint" {
	run env PROJECT_ROOT="$PROJECT_ROOT" MOLE_TEST_MODE=1 /bin/bash --noprofile --norc <<'EOF'
set -euo pipefail
source "$PROJECT_ROOT/bin/slim.sh"

SLIM_APP_PATHS=("/Applications/Demo.app")
SLIM_APP_NAMES=("Demo")
SLIM_APP_BYTES=(123456)
SLIM_APP_IDENTITIES=("1:2:3")
SLIM_APP_TEAMS=("ABCDE12345")
SLIM_APP_PLANS=("/tmp/demo-plan")

slim_render_json_plan | python3 -c '
import json
import sys

plan = json.load(sys.stdin)
assert plan["schema_version"] == 1
assert plan["command"] == "slim" and plan["dry_run"] is True
assert plan["can_apply_in_app"] is True and plan["apply_block_code"] is None
assert len(plan["plan_fingerprint"]) == 64
assert plan["total_size_bytes"] == 123456
assert plan["candidates"] == [{
    "index": 0,
    "path": "/Applications/Demo.app",
    "name": "Demo",
    "size_bytes": 123456,
    "team_id": "ABCDE12345",
}]
'
first=$(slim_plan_fingerprint)
SLIM_APP_BYTES=(654321)
second=$(slim_plan_fingerprint)
[[ "$first" != "$second" ]] || exit 1

SLIM_APP_PATHS=()
SLIM_APP_NAMES=()
SLIM_APP_BYTES=()
SLIM_APP_IDENTITIES=()
SLIM_APP_TEAMS=()
SLIM_APP_PLANS=()
slim_render_json_plan | python3 -c '
import json
import sys
plan = json.load(sys.stdin)
assert plan["can_apply_in_app"] is False
assert plan["apply_block_code"] == "no_candidates"
assert plan["candidates"] == []
'
EOF

	[[ "$status" -eq 0 ]] || { echo "$output"; return 1; }
}
