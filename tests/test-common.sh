#!/bin/sh
# Unit tests for scripts/common/common.sh and scripts/common/apps.sh.
# Both modules are pure (no source-time side effects beyond function
# definitions), so they are sourced directly with stubbed globals.
set -u

: "${TESTS_DIR:=$(cd -P "$(dirname "$0")" && pwd)}"
export TESTS_DIR
. "${TESTS_DIR}/helpers/test-helper.sh"
. "${REPO_DIR:-.}/scripts/common/filesystem.sh"
. "${REPO_DIR:-.}/scripts/common/common.sh"

# Tests must never escalate privileges (no sudo/su password prompts).
# Redefine run_as_su to execute directly; the no-privileges test below
# re-sources common.sh to exercise the real implementation safely.
run_as_su() {
    "${@}"
}

test_get_preferred_script_shell_prefers_bash() {
    local BIN_DIR="${TEST_TEMP_DIR}/bin"
    mkdir -p "${BIN_DIR}"
    printf '#!/bin/sh\nexit 0\n' > "${BIN_DIR}/bash"
    printf '#!/bin/sh\nexit 0\n' > "${BIN_DIR}/zsh"
    chmod +x "${BIN_DIR}/bash" "${BIN_DIR}/zsh"

    # does_bin_exist scans PATH: use a stub-only PATH, with a
    # symlink farm providing just the utilities this test needs
    # (rm, dirname) so real bash/zsh in /usr/bin stay invisible.
    local OLD_PATH="${PATH}"
    local UTILITY
    for UTILITY in rm dirname sed; do
        ln -s "$(command -v "${UTILITY}")" "${BIN_DIR}/${UTILITY}"
    done
    PATH="${BIN_DIR}"
    assert_equals 'bash' "$(get_preferred_script_shell)" "bash wins when present"
    rm -f "${BIN_DIR}/bash"
    assert_equals 'zsh' "$(get_preferred_script_shell)" "zsh wins when bash is absent"
    rm -f "${BIN_DIR}/zsh"
    assert_equals 'sh' "$(get_preferred_script_shell)" "sh is the fallback"
    PATH="${OLD_PATH}"
}

test_run_as_su_without_privileges_fails() {
    # Exercise the real run_as_su with privileges disabled. It must
    # refuse before reaching sudo, so no prompt can occur. Skipped
    # under root, where run_as_su legitimately executes directly.
    [ -n "${UID:-}" ] || return 0
    [ "${UID}" -ne 0 ] || return 0

    local OLD_HAS_SU="${HAS_SU_PRIVILEGES:-unset}"

    HAS_SU_PRIVILEGES=false
    . "${REPO_DIR:-.}/scripts/common/common.sh"

    assert_false "run_as_su requires SU privileges when not root" \
        run_as_su printf 'must not run\n'

    if [ "${OLD_HAS_SU}" = 'unset' ]; then unset HAS_SU_PRIVILEGES; else HAS_SU_PRIVILEGES="${OLD_HAS_SU}"; fi

    # Restore the direct-exec stub for subsequent tests.
    run_as_su() {
        "${@}"
    }
}

test_run_script_invokes_script_with_shell() {
    local SCRIPT_FILE="${TEST_TEMP_DIR}/dummy-script.sh"
    printf '%s\n' '#!/bin/sh' 'echo "ran: $1"' > "${SCRIPT_FILE}"

    local OUTPUT
    OUTPUT="$(run_script "${SCRIPT_FILE}" hello 2>/dev/null)"

    assert_file_contains_file "${OUTPUT}" 'ran: hello' "run_script executes the script with arguments"
}

assert_file_contains_file() {
    local CONTENT="${1}"
    local EXPECTED_SUBSTRING="${2}"
    local MESSAGE="${3:-}"

    case "${CONTENT}" in
        *"${EXPECTED_SUBSTRING}"*) return 0 ;;
        *)
            printf '    assertion failed: %s\n' "${MESSAGE}"
            printf '      expected output to contain: %s\n' "${EXPECTED_SUBSTRING}"
            printf '      actual output: %s\n' "${CONTENT}"
            return 1
            ;;
    esac
}

. "${REPO_DIR:-.}/scripts/common/apps.sh"

test_get_firefox_profiles_dir_precedence() {
    local OLD_HOME="${HOME}"
    local OLD_HOME_VAR_APP="${HOME_VAR_APP}"

    HOME="${TEST_TEMP_DIR}/home"
    HOME_VAR_APP="${TEST_TEMP_DIR}/var-app"
    mkdir -p "${HOME}/.mozilla/firefox"
    assert_equals "${HOME}/.mozilla/firefox" "$(get_firefox_profiles_dir)" "falls back to ~/.mozilla/firefox"

    mkdir -p "${HOME}/.librewolf"
    assert_equals "${HOME}/.librewolf" "$(get_firefox_profiles_dir)" "~/.librewolf beats ~/.mozilla/firefox"

    mkdir -p "${HOME_VAR_APP}/com.mozilla.firefox/.mozilla/firefox"
    assert_equals "${HOME_VAR_APP}/com.mozilla.firefox/.mozilla/firefox" "$(get_firefox_profiles_dir)" "flatpak firefox beats ~/.librewolf"

    mkdir -p "${HOME_VAR_APP}/io.gitlab.librewolf-community/.librewolf"
    assert_equals "${HOME_VAR_APP}/io.gitlab.librewolf-community/.librewolf" "$(get_firefox_profiles_dir)" "flatpak librewolf has highest precedence"

    HOME="${OLD_HOME}"
    HOME_VAR_APP="${OLD_HOME_VAR_APP}"
}

test_get_firefox_profile_dir() {
    local OLD_HOME="${HOME}"
    local OLD_HOME_VAR_APP="${HOME_VAR_APP}"

    HOME="${TEST_TEMP_DIR}/home"
    HOME_VAR_APP="${TEST_TEMP_DIR}/var-app"
    mkdir -p "${HOME}/.mozilla/firefox"
    printf '%s\n' '[Profile0]' 'Path=abcd1234.default-release' > "${HOME}/.mozilla/firefox/profiles.ini"

    assert_equals 'abcd1234.default-release' "$(get_firefox_profile_id)" "profile id is parsed from profiles.ini"
    assert_equals "${HOME}/.mozilla/firefox/abcd1234.default-release" "$(get_firefox_profile_dir)" "profile dir joins profiles dir and id"

    HOME="${OLD_HOME}"
    HOME_VAR_APP="${OLD_HOME_VAR_APP}"
}

test_begin
run_test "get_preferred_script_shell precedence" test_get_preferred_script_shell_prefers_bash
run_test "run_as_su without privileges" test_run_as_su_without_privileges_fails
run_test "run_script executes scripts" test_run_script_invokes_script_with_shell
run_test "get_firefox_profiles_dir precedence" test_get_firefox_profiles_dir_precedence
run_test "get_firefox_profile_dir" test_get_firefox_profile_dir
test_end
