#!/usr/bin/env bats

load helpers/common

setup_file() {
	mole_test_setup_home installer-plan
}

teardown_file() {
	mole_test_teardown_home
}

@test "installer json plan applies only chosen candidates after fingerprint verification" {
	mkdir -p "$HOME/Downloads"
	printf 'one' > "$HOME/Downloads/Plan-One.dmg"
	printf 'two' > "$HOME/Downloads/Plan-Two.pkg"
	printf 'keep' > "$HOME/Downloads/Plan-ignore.txt"

	local plan_file="$BATS_TEST_TMPDIR/plan.json"
	local error_file="$BATS_TEST_TMPDIR/plan.err"
	run env HOME="$HOME" MOLE_TEST_NO_AUTH=1 NO_COLOR=1 \
		/bin/bash -c '"$1" installer --json-plan >"$2" 2>"$3"' _ \
		"$PROJECT_ROOT/mole" "$plan_file" "$error_file"
	[[ "$status" -eq 0 ]] || { echo "$output"; cat "$error_file"; return 1; }

	local fingerprint first_index second_index
	read -r fingerprint first_index second_index < <(python3 -c '
import json
import os
import sys
plan = json.load(open(sys.argv[1]))
home = os.path.realpath(sys.argv[2])
owned = [c for c in plan["candidates"] if os.path.realpath(c["path"]).startswith(home + "/")]
assert plan["command"] == "installer" and plan["dry_run"] is True
assert plan["can_apply_in_app"] is True and plan["apply_block_code"] is None
assert len(plan["plan_fingerprint"]) == 64
one = next(c for c in owned if c["path"].endswith("Plan-One.dmg"))
two = next(c for c in owned if c["path"].endswith("Plan-Two.pkg"))
print(plan["plan_fingerprint"], one["index"], two["index"])
' "$plan_file" "$HOME") || { cat "$plan_file"; return 1; }
	[[ ${#fingerprint} -eq 64 ]] || return 1

	run env HOME="$HOME" MOLE_TEST_NO_AUTH=1 NO_COLOR=1 \
		"$PROJECT_ROOT/mole" installer --apply-plan "0000000000000000000000000000000000000000000000000000000000000000" --select "$first_index"
	[[ "$status" -eq 1 ]] || { echo "$output"; return 1; }
	[[ "$output" == *"plan changed after review"* ]] || { echo "$output"; return 1; }
	[[ -f "$HOME/Downloads/Plan-One.dmg" && -f "$HOME/Downloads/Plan-Two.pkg" ]] || return 1

	run env HOME="$HOME" MOLE_TEST_NO_AUTH=1 NO_COLOR=1 \
		"$PROJECT_ROOT/mole" installer --apply-plan "0000000000000000000000000000000000000000000000000000000000000000" --select "$first_index"
	[[ "$status" -eq 1 ]] || { echo "$output"; return 1; }
	[[ "$output" == *"plan changed after review"* ]] || { echo "$output"; return 1; }
	[[ -f "$HOME/Downloads/Plan-One.dmg" && -f "$HOME/Downloads/Plan-Two.pkg" ]] || return 1

	run env HOME="$HOME" MOLE_TEST_NO_AUTH=1 NO_COLOR=1 \
		"$PROJECT_ROOT/mole" installer --apply-plan "$fingerprint" --select "$first_index"
	[[ "$status" -eq 0 ]] || { echo "$output"; return 1; }
	[[ "$output" == *"Reviewed installer cleanup plan verified"* ]] || { echo "$output"; return 1; }
	[[ ! -e "$HOME/Downloads/Plan-One.dmg" ]] || return 1
	[[ -f "$HOME/Downloads/Plan-Two.pkg" ]] || return 1
	[[ -f "$HOME/Downloads/Plan-ignore.txt" ]] || return 1

	run env HOME="$HOME" MOLE_TEST_NO_AUTH=1 NO_COLOR=1 \
		"$PROJECT_ROOT/mole" installer --apply-plan "$fingerprint" --select "$second_index"
	[[ "$status" -eq 1 ]] || { echo "$output"; return 1; }
	[[ "$output" == *"plan changed after review"* ]] || { echo "$output"; return 1; }

	run env HOME="$HOME" "$PROJECT_ROOT/mole" installer --apply-plan "$fingerprint"
	[[ "$status" -ne 0 ]] || return 1
	[[ "$output" == *"--select"* ]] || { echo "$output"; return 1; }
}
