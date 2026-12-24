#!/bin/bash
# Structured dry-run plan for `mo optimize --json-plan`.

set -euo pipefail

if [[ -n "${MOLE_OPTIMIZE_PLAN_LOADED:-}" ]]; then
    return 0
fi
readonly MOLE_OPTIMIZE_PLAN_LOADED=1

_optimize_plan_fingerprint() {
    local material="" index digest=""
    material=$'schema_version=1\ncommand=optimize\n'
    local total=${#MOLE_OPTIMIZE_ACTIONS[@]}
    if [[ "$(optimize_outcome_total)" -ne "$total" ]]; then
        echo "Optimize task outcomes are incomplete" >&2
        return 1
    fi
    for ((index = 0; index < total; index++)); do
        material+="task=${MOLE_OPTIMIZE_ACTIONS[$index]} outcome=${MOLE_OPTIMIZE_RESULT_OUTCOMES[$index]}"$'\n'
    done
    digest=$(printf '%s' "$material" | /usr/bin/shasum -a 256) || return 1
    digest="${digest%% *}"
    [[ ${#digest} -eq 64 ]] || return 1
    case "$digest" in
        "" | *[!0-9a-f]*) return 1 ;;
    esac
    printf '%s\n' "$digest"
}

_optimize_plan_apply_block_code() {
    if [[ "$(optimize_outcome_count "$MOLE_OPTIMIZE_OUTCOME_FAILED")" -gt 0 ]]; then
        printf 'preview_failed'
    fi
}

# Print the completed optimize dry-run as one JSON object. Human-readable
# progress belongs on stderr so stdout can be decoded without parsing ANSI.
optimize_render_json_plan() {
    optimize_catalog_validate || return 1

    local total=${#MOLE_OPTIMIZE_ACTIONS[@]}
    if [[ "$(optimize_outcome_total)" -ne "$total" ]]; then
        echo "Optimize task outcomes are incomplete" >&2
        return 1
    fi

    local -a outcome_names=(
        "$MOLE_OPTIMIZE_OUTCOME_APPLIED"
        "$MOLE_OPTIMIZE_OUTCOME_UNCHANGED"
        "$MOLE_OPTIMIZE_OUTCOME_SKIPPED"
        "$MOLE_OPTIMIZE_OUTCOME_UNAVAILABLE"
        "$MOLE_OPTIMIZE_OUTCOME_ATTENTION"
        "$MOLE_OPTIMIZE_OUTCOME_FAILED"
    )
    local index task_index outcome count first=true
    local fingerprint="" block_code="" can_apply=false
    fingerprint=$(_optimize_plan_fingerprint) || return 1
    block_code=$(_optimize_plan_apply_block_code) || return 1
    [[ -n "$block_code" ]] || can_apply=true

    printf '{\n'
    printf '  "schema_version": 1,\n'
    printf '  "command": "optimize",\n'
    printf '  "dry_run": true,\n'
    printf '  "plan_fingerprint": "%s",\n' "$fingerprint"
    printf '  "can_apply_in_app": %s,\n' "$can_apply"
    if [[ -n "$block_code" ]]; then
        printf '  "apply_block_code": "%s",\n' "$block_code"
    else
        printf '  "apply_block_code": null,\n'
    fi
    printf '  "summary": {\n'
    printf '    "total": %d' "$total"
    for outcome in "${outcome_names[@]}"; do
        count=$(optimize_outcome_count "$outcome")
        printf ',\n    "%s": %d' "$outcome" "$count"
    done
    printf '\n  },\n'
    printf '  "tasks": [\n'

    for ((index = 0; index < total; index++)); do
        local action="${MOLE_OPTIMIZE_ACTIONS[$index]}"
        outcome=""
        for ((task_index = 0; task_index < total; task_index++)); do
            if [[ "${MOLE_OPTIMIZE_RESULT_ACTIONS[$task_index]}" == "$action" ]]; then
                outcome="${MOLE_OPTIMIZE_RESULT_OUTCOMES[$task_index]}"
                break
            fi
        done
        if [[ -z "$outcome" ]]; then
            echo "Optimize task outcome is missing: $action" >&2
            return 1
        fi

        local title description whitelist_name
        title=$(json_escape "${MOLE_OPTIMIZE_HEALTH_NAMES[$index]}")
        description=$(json_escape "${MOLE_OPTIMIZE_DESCRIPTIONS[$index]}")
        whitelist_name=$(json_escape "${MOLE_OPTIMIZE_WHITELIST_NAMES[$index]}")

        if [[ "$first" == "true" ]]; then
            first=false
        else
            printf ',\n'
        fi
        printf '    {"id": "%s", "title": "%s", "description": "%s", "whitelist_name": "%s", "safe_for_automatic_execution": %s, "outcome": "%s"}' \
            "$action" "$title" "$description" "$whitelist_name" \
            "${MOLE_OPTIMIZE_SAFE_VALUES[$index]}" "$outcome"
    done

    printf '\n  ]\n}\n'
}
