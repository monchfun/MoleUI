#!/bin/bash
# Structured uninstall plan and guarded in-app approval support.

set -euo pipefail

if [[ -n "${MOLE_UNINSTALL_PLAN_LOADED:-}" ]]; then
    return 0
fi
readonly MOLE_UNINSTALL_PLAN_LOADED=1

_uninstall_plan_b64() {
    printf '%s' "$1" | /usr/bin/base64 | /usr/bin/tr -d '\n'
}

_uninstall_plan_data_selection() {
    case "${MOLE_UNINSTALL_WITH_DATA:-own}" in
        1) printf 'all' ;;
        0) printf 'none' ;;
        *) printf 'own' ;;
    esac
}

# Stable identity of everything the user reviewed. Sizes and "running" state
# are excluded because they can change between two read-only scans without
# changing which paths are planned for removal. Every deletion-relevant field
# from app_details, the reviewed path classes, and unsupported selections is
# included. A changed plan therefore produces a different fingerprint.
_uninstall_plan_material() {
    printf 'schema_version=1\n'
    printf 'command=uninstall\n'
    printf 'data_selection=%s\n' "$(_uninstall_plan_data_selection)"
    printf 'delete_mode=%s\n' "${MOLE_DELETE_MODE:-trash}"

    local index=0 detail
    for detail in "${app_details[@]+"${app_details[@]}"}"; do
        IFS='|' read -r name app bundle _total encoded_files encoded_system sensitive needs_sudo is_cask cask encoded_diag encoded_review encoded_helpers sibling app_identity original_id encoded_live expected_info expected_selector <<< "$detail"
        printf 'app[%d].detail=%s\n' "$index" "$(_uninstall_plan_b64 "$name|$app|$bundle|$encoded_files|$encoded_system|$sensitive|$needs_sudo|$is_cask|$cask|$encoded_diag|$encoded_review|$encoded_helpers|$sibling|$app_identity|$original_id|$encoded_live|$expected_info|$expected_selector")"
        if declare -p _review_auto_files > /dev/null 2>&1; then
            printf 'app[%d].automatic=%s\n' "$index" "$(_uninstall_plan_b64 "${_review_auto_files[$index]:-}")"
            printf 'app[%d].personal=%s\n' "$index" "$(_uninstall_plan_b64 "${_review_personal_files[$index]:-}")"
        fi
        index=$((index + 1))
    done

    if declare -p _review_selected_paths > /dev/null 2>&1; then
        printf 'selected_personal=%s\n' "$(_uninstall_plan_b64 "$(printf '%s\n' "${_review_selected_paths[@]+"${_review_selected_paths[@]}"}")")"
    fi

    local entry
    for entry in "${blocked_apps[@]+"${blocked_apps[@]}"}"; do
        printf 'blocked=%s\n' "$(_uninstall_plan_b64 "$entry")"
    done
    for entry in "${manual_removal_apps[@]+"${manual_removal_apps[@]}"}"; do
        printf 'manual_removal=%s\n' "$(_uninstall_plan_b64 "$entry")"
    done
}

_uninstall_plan_fingerprint() {
    local digest=""
    digest=$(_uninstall_plan_material | LC_ALL=C /usr/bin/sort | /usr/bin/shasum -a 256) || return 1
    digest="${digest%% *}"
    [[ ${#digest} -eq 64 ]] || return 1
    case "$digest" in
        "" | *[!0-9a-f]*) return 1 ;;
    esac
    printf '%s\n' "$digest"
}

# Empty means the reviewed plan may be applied in-app. Codes are a stable
# contract for MoleUI; the CLI still rechecks every structural guard here.
_uninstall_plan_apply_block_code() {
    if [[ ${#blocked_apps[@]} -gt 0 || ${#manual_removal_apps[@]} -gt 0 ||
        ${#app_details[@]} -eq 0 ]]; then
        printf 'unsupported'
        return 0
    fi
    if [[ ${#app_details[@]} -ne ${#selected_apps[@]} ]]; then
        printf 'unsupported'
        return 0
    fi
    if [[ ${#running_apps[@]} -gt 0 ]]; then
        printf 'running'
        return 0
    fi
    if [[ ${#sudo_apps[@]} -gt 0 ]]; then
        printf 'requires_admin'
        return 0
    fi
    if [[ ${#brew_cask_apps[@]} -gt 0 ]]; then
        printf 'homebrew_cask'
        return 0
    fi
    if [[ "${MOLE_DELETE_MODE:-trash}" != "trash" ]]; then
        printf 'permanent_mode'
        return 0
    fi
    if [[ "${MOLE_UNINSTALL_WITH_DATA:-own}" != "own" ]]; then
        printf 'custom_data_selection'
        return 0
    fi
}

_uninstall_plan_write_string_array() {
    local list="$1" first=true item escaped=""
    while IFS= read -r item; do
        [[ -n "$item" ]] || continue
        [[ "$first" == "true" ]] || printf ', '
        first=false
        uninstall_list_json_escape_into "$item" escaped
        printf '"%s"' "$escaped"
    done <<< "$list"
}

_uninstall_plan_write_personal_array() {
    local list="$1" first=true item escaped="" selected index=0
    while IFS= read -r item; do
        [[ -n "$item" ]] || continue
        selected=false
        if mole_identity_in_list "$item" ${_review_selected_paths[@]+"${_review_selected_paths[@]}"}; then
            selected=true
        fi
        [[ "$first" == "true" ]] || printf ', '
        first=false
        uninstall_list_json_escape_into "$item" escaped
        printf '{"index": %d, "path": "%s", "selected": %s}' "$index" "$escaped" "$selected"
        index=$((index + 1))
    done <<< "$list"
}

_uninstall_plan_is_running() {
    local candidate
    for candidate in "${running_apps[@]+"${running_apps[@]}"}"; do
        [[ "$candidate" == "$1" ]] && return 0
    done
    return 1
}

# Writes one JSON object to stdout. Callers publish it through fd 4 so normal
# human diagnostics can stay on stderr without contaminating JSON stdout.
_uninstall_render_json_plan() {
    declare -F uninstall_list_json_escape_into > /dev/null 2>&1 || return 1

    local fingerprint="" block_code="" can_apply=false
    fingerprint=$(_uninstall_plan_fingerprint) || return 1
    block_code=$(_uninstall_plan_apply_block_code) || return 1
    [[ -n "$block_code" ]] || can_apply=true

    local data_selection
    data_selection=$(_uninstall_plan_data_selection)

    printf '{\n'
    printf '  "schema_version": 1,\n'
    printf '  "command": "uninstall",\n'
    printf '  "dry_run": true,\n'
    printf '  "data_selection": "%s",\n' "$data_selection"
    printf '  "delete_mode": "%s",\n' "${MOLE_DELETE_MODE:-trash}"
    printf '  "plan_fingerprint": "%s",\n' "$fingerprint"
    printf '  "can_apply_in_app": %s,\n' "$can_apply"
    if [[ -n "$block_code" ]]; then
        printf '  "apply_block_code": "%s",\n' "$block_code"
    else
        printf '  "apply_block_code": null,\n'
    fi

    printf '  "applications": ['
    local first_app=true index=0 detail
    for detail in "${app_details[@]+"${app_details[@]}"}"; do
        IFS='|' read -r name app bundle total encoded_files encoded_system sensitive needs_sudo is_cask cask encoded_diag encoded_review encoded_helpers sibling app_identity original_id encoded_live expected_info expected_selector <<< "$detail"
        local json_name="" json_path="" json_bundle="" json_cask=""
        local size_bytes=0 is_running=false review_files="" helper_ids="" auto_files="" personal_files="" leftover_text="" note
        uninstall_list_json_escape_into "$name" json_name
        uninstall_list_json_escape_into "$app" json_path
        uninstall_list_json_escape_into "$bundle" json_bundle
        uninstall_list_json_escape_into "$cask" json_cask
        [[ "$total" =~ ^[0-9]+$ ]] && size_bytes=$((total * 1024))
        _uninstall_plan_is_running "$name" && is_running=true
        review_files=$(decode_file_list "$encoded_review" "$name") || return 1
        helper_ids=$(decode_bundle_id_list "$encoded_helpers" "$name") || return 1
        if declare -p _review_auto_files > /dev/null 2>&1; then
            auto_files="${_review_auto_files[$index]:-}"
            personal_files="${_review_personal_files[$index]:-}"
        fi
        leftover_text=""
        for note in "${leftover_notes[@]+"${leftover_notes[@]}"}"; do
            [[ "${note%%|*}" == "$app" ]] || continue
            leftover_text=$(append_line "$leftover_text" "${note#*|}")
        done

        [[ "$first_app" == "true" ]] || printf ','
        first_app=false
        printf '\n    {\n'
        printf '      "index": %d,\n' "$index"
        printf '      "name": "%s",\n' "$json_name"
        printf '      "path": "%s",\n' "$json_path"
        printf '      "bundle_id": "%s",\n' "$json_bundle"
        printf '      "size_bytes": %s,\n' "$size_bytes"
        printf '      "is_running": %s,\n' "$is_running"
        printf '      "has_sensitive_data": %s,\n' "${sensitive:-false}"
        printf '      "needs_admin": %s,\n' "${needs_sudo:-false}"
        printf '      "is_homebrew_cask": %s,\n' "${is_cask:-false}"
        printf '      "homebrew_cask": "%s",\n' "$json_cask"
        printf '      "automatic_files": ['
        _uninstall_plan_write_string_array "$auto_files"
        printf '],\n'
        printf '      "personal_data": ['
        _uninstall_plan_write_personal_array "$personal_files"
        printf '],\n'
        printf '      "system_review_only_files": ['
        _uninstall_plan_write_string_array "$review_files"
        printf '],\n'
        printf '      "login_item_helpers": ['
        _uninstall_plan_write_string_array "$helper_ids"
        printf '],\n'
        printf '      "leftover_notes": ['
        _uninstall_plan_write_string_array "$leftover_text"
        printf ']\n'
        printf '    }'
        index=$((index + 1))
    done
    if [[ "$first_app" == "false" ]]; then
        printf '\n  '
    fi
    printf '],\n'

    printf '  "unsupported": ['
    local first_unsupported=true blocked_name blocked_vendor manual_name json_unsupported=""
    for blocked_detail in "${blocked_apps[@]+"${blocked_apps[@]}"}"; do
        IFS='|' read -r blocked_name blocked_vendor <<< "$blocked_detail"
        [[ "$first_unsupported" == "true" ]] || printf ','
        first_unsupported=false
        uninstall_list_json_escape_into "$blocked_name" json_unsupported
        printf '\n    {"name": "%s", "reason": "official_uninstaller", "detail": "%s"}' "$json_unsupported" "$blocked_vendor"
    done
    for manual_name in "${manual_removal_apps[@]+"${manual_removal_apps[@]}"}"; do
        [[ "$first_unsupported" == "true" ]] || printf ','
        first_unsupported=false
        uninstall_list_json_escape_into "$manual_name" json_unsupported
        printf '\n    {"name": "%s", "reason": "manual_removal", "detail": ""}' "$json_unsupported"
    done
    if [[ "$first_unsupported" == "false" ]]; then
        printf '\n  '
    fi
    printf ']\n'
    printf '}\n'
}

_uninstall_publish_json_plan() {
    local payload="" render_rc=0
    payload=$(_uninstall_render_json_plan) || render_rc=$?
    if [[ $render_rc -ne 0 || -z "$payload" ]]; then
        echo "Could not build the structured uninstall plan; nothing was removed." >&2
        return 1
    fi
    printf '%s\n' "$payload" >&4
}
