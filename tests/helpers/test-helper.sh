#!/bin/sh
# Minimal POSIX sh test harness. No external dependencies (no Bats).
#
# Usage from a test file, sourced after this helper:
#
#   . "${TESTS_DIR}/helpers/test-helper.sh"
#   test_begin
#   run_test "description" function_name
#   run_test "description" function_name arg1 arg2
#   test_end
#
# Each test function runs in a subshell with a fresh temporary
# directory exported as ${TEST_TEMP_DIR}. A test fails by returning
# a non-zero status (assert_* helpers do this) or by exiting.

# Hard guarantee of zero interaction, installed at source time so it
# covers every entry point (run-tests.sh and direct single-file runs
# alike): shadow sudo/su with stubs that fail immediately. Modules
# under test re-source common.sh, overwriting any run_as_su stub a
# test file installs, so a PATH-level block is the only reliable
# barrier — a stray call fails fast instead of prompting.
TEST_NO_PRIVILEGE_BIN_DIR="$(mktemp -d "${TMPDIR:-/tmp}/linux-setup-script-nopriv.XXXXXXXX")"
trap 'rm -rf "${TEST_NO_PRIVILEGE_BIN_DIR}"' EXIT INT TERM
for TEST_PRIVILEGE_CMD in sudo su; do
    printf '%s\n' \
        '#!/bin/sh' \
        "echo \"BLOCKED: ${TEST_PRIVILEGE_CMD} invoked during tests\" >&2" \
        'exit 1' \
        > "${TEST_NO_PRIVILEGE_BIN_DIR}/${TEST_PRIVILEGE_CMD}"
    chmod +x "${TEST_NO_PRIVILEGE_BIN_DIR}/${TEST_PRIVILEGE_CMD}"
done
PATH="${TEST_NO_PRIVILEGE_BIN_DIR}:${PATH}"
SUDO_ASKPASS=/bin/false
export PATH SUDO_ASKPASS
# Stubs removed with the process; do not leak the variable.
unset TEST_PRIVILEGE_CMD

TESTS_PASSED=0
TESTS_FAILED=0
TESTS_CURRENT=''
TEST_TEMP_DIR=''
TEST_FAILURES_FILE=''

# Assertions record failures in ${TEST_FAILURES_FILE} instead of
# relying on the test function's return status: a test function
# that runs several assertions would otherwise mask an early
# failure when a later assertion succeeds.
record_assertion_failure() {
    [ -n "${TEST_FAILURES_FILE}" ] && printf '1\n' >> "${TEST_FAILURES_FILE}"
    return 1
}

assert_equals() {
    local EXPECTED="${1}"
    local ACTUAL="${2}"
    local MESSAGE="${3:-}"

    if [ "${EXPECTED}" != "${ACTUAL}" ]; then
        printf '    assertion failed: %s\n' "${MESSAGE}"
        printf '      expected: %s\n' "${EXPECTED}"
        printf '      actual:   %s\n' "${ACTUAL}"
        record_assertion_failure
        return 1
    fi

    return 0
}

assert_status() {
    local EXPECTED_STATUS="${1}"
    local ACTUAL_STATUS="${2}"
    local MESSAGE="${3:-}"

    assert_equals "${EXPECTED_STATUS}" "${ACTUAL_STATUS}" "${MESSAGE}"
}

assert_true() {
    local MESSAGE="${1:-}"
    shift

    if ! "$@"; then
        printf '    assertion failed (expected success): %s\n' "${MESSAGE}"
        record_assertion_failure
        return 1
    fi

    return 0
}

assert_false() {
    local MESSAGE="${1:-}"
    shift

    if "$@"; then
        printf '    assertion failed (expected failure): %s\n' "${MESSAGE}"
        record_assertion_failure
        return 1
    fi

    return 0
}

assert_file_exists() {
    local PATH_TO_CHECK="${1}"
    local MESSAGE="${2:-}"

    if [ ! -f "${PATH_TO_CHECK}" ]; then
        printf '    assertion failed: %s\n' "${MESSAGE}"
        printf '      file does not exist: %s\n' "${PATH_TO_CHECK}"
        record_assertion_failure
        return 1
    fi

    return 0
}

assert_dir_exists() {
    local PATH_TO_CHECK="${1}"
    local MESSAGE="${2:-}"

    if [ ! -d "${PATH_TO_CHECK}" ]; then
        printf '    assertion failed: %s\n' "${MESSAGE}"
        printf '      directory does not exist: %s\n' "${PATH_TO_CHECK}"
        record_assertion_failure
        return 1
    fi

    return 0
}

assert_file_absent() {
    local PATH_TO_CHECK="${1}"
    local MESSAGE="${2:-}"

    if [ -e "${PATH_TO_CHECK}" ]; then
        printf '    assertion failed: %s\n' "${MESSAGE}"
        printf '      path unexpectedly exists: %s\n' "${PATH_TO_CHECK}"
        record_assertion_failure
        return 1
    fi

    return 0
}

assert_file_contains() {
    local PATH_TO_CHECK="${1}"
    local EXPECTED_SUBSTRING="${2}"
    local MESSAGE="${3:-}"

    if ! grep -qF "${EXPECTED_SUBSTRING}" "${PATH_TO_CHECK}" 2>/dev/null; then
        printf '    assertion failed: %s\n' "${MESSAGE}"
        printf '      expected %s to contain: %s\n' "${PATH_TO_CHECK}" "${EXPECTED_SUBSTRING}"
        record_assertion_failure
        return 1
    fi

    return 0
}

test_begin() {
    TESTS_PASSED=0
    TESTS_FAILED=0
    TESTS_CURRENT=''
    TEST_TEMP_DIR=''
}

run_test() {
    local DESCRIPTION="${1}"
    local TEST_FUNCTION="${2}"
    shift 2

    TESTS_CURRENT="${DESCRIPTION}"
    TEST_FAILURES_FILE=''
    TEST_TEMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/linux-setup-script-tests.XXXXXXXX")" || return 1
    export TEST_TEMP_DIR

    printf 'test: %s\n' "${DESCRIPTION}"

    TEST_FAILURES_FILE="${TEST_TEMP_DIR}/assertion-failures"
    export TEST_FAILURES_FILE
    : > "${TEST_FAILURES_FILE}"

    if ( "${TEST_FUNCTION}" "${@}" ) && [ ! -s "${TEST_FAILURES_FILE}" ]; then
        TESTS_PASSED=$((TESTS_PASSED + 1))
    else
        TESTS_FAILED=$((TESTS_FAILED + 1))
        printf '  FAIL: %s\n' "${DESCRIPTION}"
    fi

    TEST_FAILURES_FILE=''

    rm -rf "${TEST_TEMP_DIR}"
    TEST_TEMP_DIR=''
}

test_end() {
    printf '\n%d passed, %d failed\n' "${TESTS_PASSED}" "${TESTS_FAILED}"

    [ "${TESTS_FAILED}" -eq 0 ]
}
