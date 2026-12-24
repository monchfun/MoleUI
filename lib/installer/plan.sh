#!/bin/bash
# Structured installer cleanup plan and guarded in-app apply.

set -euo pipefail

if [[ -n "${MOLE_INSTALLER_PLAN_LOADED:-}" ]]; then
    return 0
fi
readonly MOLE_INSTALLER_PLAN_LOADED=1

installer_plan_fingerprint() {
    local material="" index count=${#INSTALLER_PATHS[@]} digest=""
    material=$'schema_version=1\ncommand=installer\n'
    for ((index = 0; index < count; index++)); do
        material+="candidate=$index|${INSTALLER_PATHS[$index]}|${INSTALLER_SIZES[$index]}|${INSTALLER_SOURCES[$index]}"$'\n'
    done
    digest=$(printf '%s' "$material" | LC_ALL=C /usr/bin/shasum -a 256) || return 1
    digest="${digest%% *}"
    [[ ${#digest} -eq 64 ]] || return 1
    case "$digest" in
        "" | *[!0-9a-f]*) return 1 ;;
    esac
    printf '%s\n' "$digest"
}

installer_plan_apply_block_code() {
    if [[ ${#INSTALLER_PATHS[@]} -eq 0 ]]; then
        printf 'no_candidates'
    fi
}

installer_render_json_plan() {
    declare -F history_json_escape > /dev/null 2>&1 || return 1
    local fingerprint="" block_code="" can_apply=false
    fingerprint=$(installer_plan_fingerprint) || return 1
    block_code=$(installer_plan_apply_block_code) || return 1
    [[ -n "$block_code" ]] || can_apply=true

    local total_bytes=0 index size size_valid count=${#INSTALLER_PATHS[@]}
    for ((index = 0; index < count; index++)); do
        size="${INSTALLER_SIZES[$index]:-0}"
        [[ "$size" =~ ^[0-9]+$ ]] || size=0
        total_bytes=$((total_bytes + size))
    done

    printf '{\n'
    printf '  "schema_version": 1,\n'
    printf '  "command": "installer",\n'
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
    local first=true path size_value source json_path json_source
    for ((index = 0; index < count; index++)); do
        path="${INSTALLER_PATHS[$index]}"
        size_value="${INSTALLER_SIZES[$index]:-0}"
        [[ "$size_value" =~ ^[0-9]+$ ]] || size_value=0
        source="${INSTALLER_SOURCES[$index]:-}"
        json_path=$(history_json_escape "$path")
        json_source=$(history_json_escape "$source")
        [[ "$first" == "true" ]] || printf ','
        first=false
        printf '\n    {"index": %d, "path": "%s", "size_bytes": %s, "source": "%s"}' \
            "$index" "$json_path" "$size_value" "$json_source"
    done
    if [[ "$first" == "false" ]]; then
        printf '\n  '
    fi
    printf ']\n'
    printf '}\n'
}

installer_publish_json_plan() {
    local payload="" render_rc=0
    payload=$(installer_render_json_plan) || render_rc=$?
    if [[ $render_rc -ne 0 || -z "$payload" ]]; then
        echo "Could not build the installer cleanup plan; no files were removed." >&2
        return 1
    fi
    printf '%s\n' "$payload" >&4
}
