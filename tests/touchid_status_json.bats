#!/usr/bin/env bats

load helpers/common

setup_file() {
	mole_test_setup_home touchid-status
}

teardown_file() {
	mole_test_teardown_home
}

@test "touchid status json reports the configured state" {
	run env HOME="$HOME" MOLE_TEST_NO_AUTH=1 "$PROJECT_ROOT/mole" touchid status --json
	[[ "$status" -eq 0 ]] || { echo "$output"; return 1; }
	printf '%s\n' "$output" | python3 -c '
import json
import sys
data = json.load(sys.stdin)
assert data["command"] == "touchid"
assert isinstance(data["enabled"], bool)
'
}

@test "touchid json is rejected for a non-status action" {
	run env HOME="$HOME" MOLE_TEST_NO_AUTH=1 "$PROJECT_ROOT/mole" touchid enable --json
	[[ "$status" -ne 0 ]] || return 1
	[[ "$output" == *"--json is supported only with"* ]] || { echo "$output"; return 1; }
}
