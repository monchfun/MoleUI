#!/usr/bin/env bats

load helpers/common

setup_file() {
	mole_test_setup_home uninstall-plan
}

teardown_file() {
	mole_test_teardown_home
}

@test "uninstall structured plan renders path classes, selection, and stable fingerprint" {
	run env PROJECT_ROOT="$PROJECT_ROOT" /bin/bash --noprofile --norc <<'EOF'
set -euo pipefail
source "$PROJECT_ROOT/bin/uninstall.sh"

b64() { printf '%s' "$1" | /usr/bin/base64 | /usr/bin/tr -d '\n'; }

selected_apps=("0|/Applications/Demo.app|Demo|com.example.demo|1|Today|1")
files=$'/Users/test/Library/Caches/test.demo/leftover\n/Users/test/Library/Preferences/test.demo.plist'
review_files="/Library/LaunchDaemons/test.demo.plist"
helper_ids="test.demo.helper"
app_details=("Demo|/Applications/Demo.app|com.example.demo|10|$(b64 "$files")||false|false|false|||$(b64 "$review_files")|$(b64 "$helper_ids")|none|1:2:3|com.example.demo||4:5:6|")
_review_auto_files=("/Users/test/Library/Caches/test.demo/leftover")
_review_personal_files=($'/Users/test/Library/Preferences/test.demo.plist\n/Users/test/Library/Application Support/Demo')
_review_selected_paths=("/Users/test/Library/Preferences/test.demo.plist")
running_apps=()
sudo_apps=()
brew_cask_apps=()
blocked_apps=()
manual_removal_apps=()
leftover_notes=("/Applications/Demo.app|Leftovers kept (scan timed out)")
MOLE_UNINSTALL_WITH_DATA=own
MOLE_DELETE_MODE=trash

plan=$(_uninstall_render_json_plan)
printf '%s' "$plan" | python3 -c '
import json
import sys

plan = json.load(sys.stdin)
assert plan["schema_version"] == 1
assert plan["command"] == "uninstall" and plan["dry_run"] is True
assert plan["data_selection"] == "own" and plan["delete_mode"] == "trash"
assert len(plan["plan_fingerprint"]) == 64
assert plan["can_apply_in_app"] is True and plan["apply_block_code"] is None
app = plan["applications"][0]
assert app["index"] == 0
assert app["name"] == "Demo" and app["size_bytes"] == 10240
assert app["automatic_files"] == ["/Users/test/Library/Caches/test.demo/leftover"]
assert app["personal_data"] == [
    {"index": 0, "path": "/Users/test/Library/Preferences/test.demo.plist", "selected": True},
    {"index": 1, "path": "/Users/test/Library/Application Support/Demo", "selected": False},
]
assert app["system_review_only_files"] == ["/Library/LaunchDaemons/test.demo.plist"]
assert app["login_item_helpers"] == ["test.demo.helper"]
assert app["leftover_notes"] == ["Leftovers kept (scan timed out)"]
'

before=$(_uninstall_plan_fingerprint)
[[ "$before" == "$(printf '%s' "$plan" | python3 -c 'import json,sys; print(json.load(sys.stdin)["plan_fingerprint"])')" ]] || exit 1

# Running state and size do not change the reviewed path plan.
running_apps=("Demo")
plan_running=$(_uninstall_render_json_plan)
printf '%s' "$plan_running" | python3 -c '
import json
import sys
plan = json.load(sys.stdin)
assert plan["can_apply_in_app"] is False
assert plan["apply_block_code"] == "running"
assert plan["applications"][0]["is_running"] is True
'
[[ "$before" == "$(_uninstall_plan_fingerprint)" ]] || exit 1

# Changing the personal-data selection changes the fingerprint.
running_apps=()
_review_selected_paths=()
after=$(_uninstall_plan_fingerprint)
[[ "$before" != "$after" ]] || exit 1
EOF

	[[ "$status" -eq 0 ]] || { echo "$output"; return 1; }
}

@test "uninstall json plan applies multiple apps with per-app data selection" {
	mole_test_fake_command brew 'exit 0'

	local app_one="$HOME/Applications/MoleUI Multi One.app"
	local app_two="$HOME/Applications/MoleUI Multi Two.app"
	local app_id
	for spec in "one|MoleUI Multi One|com.example.moleui-multi-one" "two|MoleUI Multi Two|com.example.moleui-multi-two"; do
		IFS='|' read -r app_id app_name bundle_id <<< "$spec"
		local app_path="$HOME/Applications/$app_name.app"
		mkdir -p "$app_path/Contents/MacOS"
		cat > "$app_path/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$bundle_id</string>
<key>CFBundleName</key><string>$app_name</string>
<key>CFBundleExecutable</key><string>Fixture</string>
<key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
PLIST
		printf '#!/bin/bash\nexit 0\n' > "$app_path/Contents/MacOS/Fixture"
		chmod +x "$app_path/Contents/MacOS/Fixture"
	done
	mkdir -p "$HOME/Library/Preferences"
	printf 'one\n' > "$HOME/Library/Preferences/com.example.moleui-multi-one.plist"
	printf 'two\n' > "$HOME/Library/Preferences/com.example.moleui-multi-two.plist"

	local plan_file="$BATS_TEST_TMPDIR/multi-plan.json"
	local error_file="$BATS_TEST_TMPDIR/multi-plan.err"
	env HOME="$HOME" MOLE_TEST_MODE=1 MOLE_TEST_TRASH_DIR="$HOME/test-trash" NO_COLOR=1 \
		"$PROJECT_ROOT/mole" uninstall --json-plan -- "$app_one" "$app_two" > "$plan_file" 2> "$error_file"
	local plan_status=$?
	[[ "$plan_status" -eq 0 ]] || { cat "$error_file"; return 1; }
	local fingerprint tokens
	IFS=$'\t' read -r fingerprint tokens < <(python3 -c '
import json
import sys

plan = json.load(open(sys.argv[1]))
assert plan["can_apply_in_app"] is True and plan["apply_block_code"] is None
assert len(plan["applications"]) == 2
tokens = []
for app in plan["applications"]:
    chosen = [str(item["index"]) for item in app["personal_data"] if item["selected"]]
    if app["name"] == "MoleUI Multi One":
        chosen = []
    app_index = app["index"]
    if chosen:
        tokens.extend(f"{app_index}:{index}" for index in chosen)
    else:
        tokens.append(f"{app_index}:")
assert any(token.endswith(":") for token in tokens)
assert any(":" in token and not token.endswith(":") for token in tokens)
print(plan["plan_fingerprint"] + "\t" + ",".join(sorted(tokens)))
' "$plan_file") || { cat "$plan_file"; return 1; }
	[[ -n "$fingerprint" && -n "$tokens" ]] || return 1

	run env HOME="$HOME" MOLE_TEST_MODE=1 MOLE_TEST_TRASH_DIR="$HOME/test-trash" NO_COLOR=1 \
		"$PROJECT_ROOT/mole" uninstall --apply-plan "$fingerprint" --select-data "$tokens" -- "$app_one" "$app_two"
	[[ "$status" -eq 0 ]] || { echo "$output"; return 1; }
	[[ "$output" == *"Reviewed uninstall plan verified"* ]] || { echo "$output"; return 1; }
	[[ ! -e "$app_one" && ! -e "$app_two" ]] || return 1
	[[ -e "$HOME/Library/Preferences/com.example.moleui-multi-one.plist" ]] || return 1
	[[ ! -e "$HOME/Library/Preferences/com.example.moleui-multi-two.plist" ]] || return 1
}

@test "uninstall json plan is pure stdout JSON and apply requires the unchanged fingerprint" {
	# The Homebrew ownership probe asks the brew CLI; this fixture is not a cask.
	mole_test_fake_command brew 'exit 0'

	local app="$HOME/Applications/MoleUI Plan Fixture.app"
	mkdir -p "$app/Contents/MacOS" "$HOME/Library/Preferences"
	cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.example.moleui-plan-fixture</string>
<key>CFBundleName</key><string>MoleUI Plan Fixture</string>
<key>CFBundleDisplayName</key><string>MoleUI Plan Fixture</string>
<key>CFBundleExecutable</key><string>Fixture</string>
<key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
PLIST
	printf '#!/bin/bash\nexit 0\n' > "$app/Contents/MacOS/Fixture"
	chmod +x "$app/Contents/MacOS/Fixture"
	printf 'fixture\n' > "$HOME/Library/Preferences/com.example.moleui-plan-fixture.plist"

	local plan_file="$BATS_TEST_TMPDIR/plan.json"
	local error_file="$BATS_TEST_TMPDIR/plan.err"
	local apply_err="$BATS_TEST_TMPDIR/apply.err"
	run env HOME="$HOME" MOLE_TEST_MODE=1 MOLE_TEST_TRASH_DIR="$HOME/test-trash" NO_COLOR=1 \
		/bin/bash -c '"$1" uninstall --json-plan -- "$2" >"$3" 2>"$4"' _ \
		"$PROJECT_ROOT/mole" "$app" "$plan_file" "$error_file"
	[[ "$status" -eq 0 ]] || { echo "$output"; cat "$error_file"; return 1; }
	if grep -q "DRY RUN MODE" "$plan_file"; then
		echo "human transcript leaked to JSON stdout"
		return 1
	fi
	run env HOME="$HOME" "$PROJECT_ROOT/mole" history --json --limit 20
	[[ "$status" -eq 0 ]] || { echo "$output"; return 1; }
	[[ "$output" != *"uninstall-dry-run"* ]] || { echo "$output"; return 1; }

	local fingerprint
	fingerprint=$(python3 -c '
import json
import sys
plan = json.load(open(sys.argv[1]))
assert plan["command"] == "uninstall" and plan["dry_run"] is True
assert plan["can_apply_in_app"] is True and plan["apply_block_code"] is None
assert len(plan["applications"]) == 1
app = plan["applications"][0]
assert app["name"] == "MoleUI Plan Fixture"
assert app["path"].endswith("/Applications/MoleUI Plan Fixture.app")
assert any(item["selected"] for item in app["personal_data"])
print(plan["plan_fingerprint"])
' "$plan_file") || { cat "$plan_file"; return 1; }
	[[ ${#fingerprint} -eq 64 ]] || return 1

	# A stale or fabricated fingerprint must not remove anything.
	run env HOME="$HOME" MOLE_TEST_MODE=1 MOLE_TEST_TRASH_DIR="$HOME/test-trash" NO_COLOR=1 \
		"$PROJECT_ROOT/mole" uninstall --apply-plan "0000000000000000000000000000000000000000000000000000000000000000" -- "MoleUI Plan Fixture"
	[[ "$status" -eq 1 ]] || { echo "$output"; return 1; }
	[[ "$output" == *"plan changed after review"* ]] || { echo "$output"; return 1; }
	[[ -d "$app" ]] || return 1

	# Changing the app bundle invalidates the reviewed fingerprint.
	/bin/sleep 1
	printf 'changed\n' > "$app/plan-change.txt"
	run env HOME="$HOME" MOLE_TEST_MODE=1 MOLE_TEST_TRASH_DIR="$HOME/test-trash" NO_COLOR=1 \
		"$PROJECT_ROOT/mole" uninstall --apply-plan "$fingerprint" -- "MoleUI Plan Fixture" 2> "$apply_err"
	[[ "$status" -eq 1 ]] || { echo "$output"; cat "$apply_err"; return 1; }
	[[ "$output" == *"plan changed after review"* ]] || { echo "$output"; cat "$apply_err"; return 1; }
	[[ -d "$app" ]] || return 1

	# A fresh plan for the changed app can still be applied without a TTY.
	run env HOME="$HOME" MOLE_TEST_MODE=1 MOLE_TEST_TRASH_DIR="$HOME/test-trash" NO_COLOR=1 \
		/bin/bash -c '"$1" uninstall --json-plan -- "$2" >"$3" 2>"$4"' _ \
		"$PROJECT_ROOT/mole" "MoleUI Plan Fixture" "$plan_file" "$error_file"
	[[ "$status" -eq 0 ]] || { cat "$error_file"; return 1; }
	fingerprint=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["plan_fingerprint"])' "$plan_file") || return 1
	run env HOME="$HOME" MOLE_TEST_MODE=1 MOLE_TEST_TRASH_DIR="$HOME/test-trash" NO_COLOR=1 \
		"$PROJECT_ROOT/mole" uninstall --apply-plan "$fingerprint" --select-data "" -- "$app"
	[[ "$status" -eq 0 ]] || { echo "$output"; return 1; }
	[[ "$output" == *"Reviewed uninstall plan verified"* ]] || { echo "$output"; return 1; }
	[[ ! -e "$app" ]] || return 1
	[[ -e "$HOME/Library/Preferences/com.example.moleui-plan-fixture.plist" ]] || return 1

	# Structured flags reject options outside the reviewed contract.
	run env HOME="$HOME" "$PROJECT_ROOT/mole" uninstall --json-plan --permanent -- "MoleUI Plan Fixture"
	[[ "$status" -ne 0 ]] || return 1
	[[ "$output" == *"default personal-data selection and Trash only"* ]] || { echo "$output"; return 1; }
	run env HOME="$HOME" "$PROJECT_ROOT/mole" uninstall --apply-plan not-a-fingerprint -- "MoleUI Plan Fixture"
	[[ "$status" -ne 0 ]] || return 1
	[[ "$output" == *"lowercase SHA-256 fingerprint"* ]] || { echo "$output"; return 1; }
}
