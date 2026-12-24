#!/usr/bin/env bats

load helpers/common

setup_file() {
	mole_test_setup_home optimize-json-plan
}

teardown_file() {
	mole_test_teardown_home
}

@test "optimize json plan carries the catalog task metadata and outcome totals" {
	run env PROJECT_ROOT="$PROJECT_ROOT" /bin/bash --noprofile --norc <<'EOF'
set -euo pipefail
source "$PROJECT_ROOT/lib/core/common.sh"
source "$PROJECT_ROOT/lib/optimize/catalog.sh"
source "$PROJECT_ROOT/lib/optimize/outcomes.sh"
source "$PROJECT_ROOT/lib/check/health_json.sh"
source "$PROJECT_ROOT/lib/optimize/plan.sh"

total=${#MOLE_OPTIMIZE_ACTIONS[@]}
optimize_outcomes_reset
for ((index = 0; index < total; index++)); do
    optimize_task_start
    case "$index" in
        0) outcome=applied ;;
        1) outcome=skipped ;;
        2) outcome=attention ;;
        *) outcome=unchanged ;;
    esac
    optimize_task_result "$outcome"
    optimize_task_finish "${MOLE_OPTIMIZE_ACTIONS[$index]}"
done

optimize_render_json_plan | python3 -c '
import json
import sys
from collections import Counter

plan = json.load(sys.stdin)
tasks = plan["tasks"]
counts = Counter(task["outcome"] for task in tasks)
assert plan["schema_version"] == 1
assert plan["command"] == "optimize"
assert plan["dry_run"] is True
assert len(plan["plan_fingerprint"]) == 64
assert plan["can_apply_in_app"] is True
assert plan["apply_block_code"] is None
assert plan["summary"]["total"] == len(tasks)
assert len({task["id"] for task in tasks}) == len(tasks)
for outcome in ("applied", "unchanged", "skipped", "unavailable", "attention", "failed"):
    assert plan["summary"][outcome] == counts[outcome]
assert all(task["title"] and task["description"] and task["whitelist_name"] for task in tasks)
assert all(task["safe_for_automatic_execution"] is True for task in tasks)
assert tasks[0]["outcome"] == "applied"
assert tasks[1]["outcome"] == "skipped"
assert tasks[2]["outcome"] == "attention"
'

first_fingerprint=$(optimize_render_json_plan | python3 -c '
import json
import sys
print(json.load(sys.stdin)["plan_fingerprint"])
')

optimize_outcomes_reset
for ((index = 0; index < total; index++)); do
    optimize_task_start
    outcome=unchanged
    if [[ "$index" -eq 0 ]]; then outcome=failed; fi
    optimize_task_result "$outcome"
    optimize_task_finish "${MOLE_OPTIMIZE_ACTIONS[$index]}"
done
optimize_render_json_plan | python3 -c '
import json
import sys

plan = json.load(sys.stdin)
assert plan["summary"]["failed"] == 1
assert plan["can_apply_in_app"] is False
assert plan["apply_block_code"] == "preview_failed"
'
second_fingerprint=$(optimize_render_json_plan | python3 -c '
import json
import sys
print(json.load(sys.stdin)["plan_fingerprint"])
')
[[ "$first_fingerprint" != "$second_fingerprint" ]] || exit 1

# A partially populated run must fail instead of emitting an incomplete plan.
optimize_outcomes_reset
if optimize_render_json_plan >/dev/null 2>&1; then
    echo "incomplete plan was accepted"
    exit 1
fi
EOF

	[[ "$status" -eq 0 ]] || { echo "$output"; return 1; }
}

@test "optimize json plan flag writes only JSON to stdout and dry-run logs to stderr" {
	# Give the commands that inspect host settings stable fixture answers.
	mole_test_fake_command mdfind
	# shellcheck disable=SC2016 # The generated stub reads its own arguments.
	mole_test_fake_command mdutil '[[ "$#" -eq 2 && "$1" == -s && "$2" == / ]] || exit 97
printf "/:\n\tIndexing disabled.\n"'
	# defaults uses cfprefsd's user domain even with a fixture HOME.
	# shellcheck disable=SC2016 # The generated stub reads its own arguments.
	mole_test_fake_command defaults '[[ "${1:-}" == read ]] && exit 1
printf "UNEXPECTED defaults %s\n" "$*" >&2
exit 97'

	local plan_file="$BATS_TEST_TMPDIR/optimize-plan.json"
	local err_file="$BATS_TEST_TMPDIR/optimize-plan.err"
	run env HOME="$HOME" MOLE_TEST_NO_AUTH=1 MOLE_ASSUME_VPN_ACTIVE=0 NO_COLOR=1 \
		/bin/bash -c '"$1" optimize --json-plan >"$2" 2>"$3"' _ \
		"$PROJECT_ROOT/mole" "$plan_file" "$err_file"

	[[ "$status" -eq 0 ]] || { echo "$output"; return 1; }
	[[ -s "$plan_file" ]] || { echo "missing JSON plan"; return 1; }
	[[ -s "$err_file" ]] || { echo "missing human preview transcript"; return 1; }
	grep -q "DRY RUN MODE" "$err_file" || { echo "$(cat "$err_file")"; return 1; }
	if grep -q "DRY RUN MODE" "$plan_file"; then
		echo "human transcript leaked onto JSON stdout"
		return 1
	fi

	python3 -c '
import json
import sys

plan = json.load(open(sys.argv[1]))
assert plan["command"] == "optimize"
assert plan["dry_run"] is True
assert len(plan["plan_fingerprint"]) == 64
assert plan["can_apply_in_app"] is True
assert plan["apply_block_code"] is None
assert plan["summary"]["total"] == len(plan["tasks"])
assert plan["summary"]["failed"] == 0
' "$plan_file"
}

@test "optimize apply-plan rejects a changed fingerprint and applies the reviewed plan" {
	mole_test_fake_command mdfind
	# shellcheck disable=SC2016 # The generated stub reads its own arguments.
	mole_test_fake_command mdutil '[[ "$#" -eq 2 && "$1" == -s && "$2" == / ]] || exit 97
printf "/:\n\tIndexing disabled.\n"'
	# shellcheck disable=SC2016 # The generated stub reads its own arguments.
	mole_test_fake_command defaults 'if [[ "${1:-}" == read ]]; then exit 1; fi
if [[ "${1:-}" == write || "${1:-}" == delete ]]; then exit 0; fi
exit 97'
	mole_test_fake_command qlmanage 'exit 0'

	local plan_file="$BATS_TEST_TMPDIR/optimize-apply-plan.json"
	local err_file="$BATS_TEST_TMPDIR/optimize-apply-plan.err"
	run env HOME="$HOME" MOLE_TEST_NO_AUTH=1 MOLE_ASSUME_VPN_ACTIVE=0 NO_COLOR=1 \
		/bin/bash -c '"$1" optimize --json-plan >"$2" 2>"$3"' _ \
		"$PROJECT_ROOT/mole" "$plan_file" "$err_file"
	[[ "$status" -eq 0 ]] || { echo "$output"; cat "$err_file"; return 1; }

	local fingerprint
	fingerprint=$(python3 -c '
import json
import sys
plan = json.load(open(sys.argv[1]))
assert plan["can_apply_in_app"] is True
print(plan["plan_fingerprint"])
' "$plan_file") || return 1
	[[ ${#fingerprint} -eq 64 ]] || return 1

	run env HOME="$HOME" MOLE_TEST_NO_AUTH=1 MOLE_ASSUME_VPN_ACTIVE=0 NO_COLOR=1 \
		"$PROJECT_ROOT/mole" optimize --apply-plan "0000000000000000000000000000000000000000000000000000000000000000"
	[[ "$status" -eq 1 ]] || { echo "$output"; return 1; }
	[[ "$output" == *"plan changed after review"* ]] || { echo "$output"; return 1; }

	run env HOME="$HOME" MOLE_TEST_NO_AUTH=1 MOLE_ASSUME_VPN_ACTIVE=0 NO_COLOR=1 \
		"$PROJECT_ROOT/mole" optimize --apply-plan "$fingerprint"
	[[ "$status" -eq 0 ]] || { echo "$output"; return 1; }
	[[ "$output" == *"Reviewed optimize plan verified"* ]] || { echo "$output"; return 1; }
	[[ "$output" == *"Optimization Complete"* ]] || { echo "$output"; return 1; }

	run env HOME="$HOME" "$PROJECT_ROOT/mole" optimize --apply-plan not-a-fingerprint
	[[ "$status" -ne 0 ]] || return 1
	[[ "$output" == *"lowercase SHA-256 fingerprint"* ]] || { echo "$output"; return 1; }
	run env HOME="$HOME" "$PROJECT_ROOT/mole" optimize --apply-plan "$fingerprint" --dry-run
	[[ "$status" -ne 0 ]] || return 1
	[[ "$output" == *"cannot be combined with --dry-run"* ]] || { echo "$output"; return 1; }
}
