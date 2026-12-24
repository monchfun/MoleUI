#!/bin/bash
# Structured slim candidate plan and guarded in-app apply.

set -euo pipefail

if [[ -n "${MOLE_SLIM_PLAN_LOADED:-}" ]]; then
    return 0
fi
readonly MOLE_SLIM_PLAN_LOADED=1

slim_plan_fingerprint() {
    local material="" index count=${#SLIM_APP_PATHS[@]} digest=""
    material=$'schema_version=1\ncommand=slim\n'
    for ((index = 0; index < count; index++)); do
        material+="candidate=$index|${SLIM_APP_PATHS[$index]}|${SLIM_APP_NAMES[$index]}|${SLIM_APP_BYTES[$index]}|${SLIM_APP_IDENTITIES[$index]}|${SLIM_APP_TEAMS[$index]}"$'\n'
    done
    digest=$(printf '%s' "$material" | LC_ALL=C /usr/bin/shasum -a 256) || return 1
    digest="${digest%% *}"
    [[ ${#digest} -eq 64 ]] || return 1
    case "$digest" in
        "" | *[!0-9a-f]*) return 1 ;;
    esac
    printf '%s\n' "$digest"
}

slim_plan_apply_block_code() {
    if [[ ${#SLIM_APP_PATHS[@]} -eq 0 ]]; then
        printf 'no_candidates'
    fi
}

slim_render_json_plan() {
    declare -F history_json_escape > /dev/null 2>&1 || return 1
    local fingerprint="" block_code="" can_apply=false
    fingerprint=$(slim_plan_fingerprint) || return 1
    block_code=$(slim_plan_apply_block_code) || return 1
    [[ -n "$block_code" ]] || can_apply=true

    local total_bytes=0 index size_value count=${#SLIM_APP_PATHS[@]}
    for ((index = 0; index < count; index++)); do
        size_value="${SLIM_APP_BYTES[$index]:-0}"
        [[ "$size_value" =~ ^[0-9]+$ ]] || size_value=0
        total_bytes=$((total_bytes + size_value))
    done

    printf '{\n'
    printf '  "schema_version": 1,\n'
    printf '  "command": "slim",\n'
    printf '  "dry_run": true,\n'
    printf '  "plan_fingerprint": "%s",\n' "$fingerprint"
    printf '  "can_apply_in_app": %s,\n' "$can_apply"
    if [[ -n "$block_code" ]]; then
        printf '  "apply_block_code": "%s",\n' "$block_code"
    else
        printf '  "apply_block_code": null,\n'
    fi
    printf '  "total_size_bytes": %s,\n' "$total_bytes"
    printf '  "candidates": ['
    local first=true path name value team json_path json_name json_team
    for ((index = 0; index < count; index++)); do
        path="${SLIM_APP_PATHS[$index]}"
        name="${SLIM_APP_NAMES[$index]}"
        value="${SLIM_APP_BYTES[$index]:-0}"
        team="${SLIM_APP_TEAMS[$index]:-}"
        [[ "$value" =~ ^[0-9]+$ ]] || value=0
        json_path=$(history_json_escape "$path")
        json_name=$(history_json_escape "$name")
        json_team=$(history_json_escape "$team")
        [[ "$first" == "true" ]] || printf ','
        first=false
        printf '\n    {"index": %d, "path": "%s", "name": "%s", "size_bytes": %s, "team_id": "%s"}' \
            "$index" "$json_path" "$json_name" "$value" "$json_team"
    done
    if [[ "$first" == "false" ]]; then
        printf '\n  '
    fi
    printf ']\n'
    printf '}\n'
}

slim_publish_json_plan() {
    local payload="" render_rc=0
    payload=$(slim_render_json_plan) || render_rc=$?
    if [[ $render_rc -ne 0 || -z "$payload" ]]; then
        echo "Could not build the structured slim plan; no apps were changed." >&2
        return 1
    fi
    printf '%s\n' "$payload" >&4
}
