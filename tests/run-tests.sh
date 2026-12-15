#!/bin/sh
# Runs every tests/test-*.sh unit test file.
# Each test file is executed in its own shell process so that
# sourcing a module under test cannot leak state into other files.
set -u

TESTS_DIR="$(cd -P "$(dirname "$0")" && pwd)"
export TESTS_DIR

# shellcheck disable=SC2034 # TESTS_DIR is re-exported for test files
cd "${TESTS_DIR}/.." || exit 1

# The sudo/su block lives in helpers/test-helper.sh, sourced by
# every test file before any module under test. It is deliberately
# not duplicated here: a runner-only block left direct single-file
# runs unprotected.

FAILED_FILES=0
TOTAL_FILES=0

for TEST_FILE in "${TESTS_DIR}"/test-*.sh; do
    [ -e "${TEST_FILE}" ] || continue
    TOTAL_FILES=$((TOTAL_FILES + 1))

    printf '\n===== %s =====\n' "${TEST_FILE##*/}"

    if sh "${TEST_FILE}"; then
        :
    else
        FAILED_FILES=$((FAILED_FILES + 1))
    fi
done

printf '\nTest files: %d run, %d failed\n' "${TOTAL_FILES}" "${FAILED_FILES}"

[ "${FAILED_FILES}" -eq 0 ]
