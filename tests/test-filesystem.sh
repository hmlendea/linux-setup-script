#!/bin/sh
# Unit tests for scripts/common/filesystem.sh
set -u

: "${TESTS_DIR:=$(cd -P "$(dirname "$0")" && pwd)}"
export TESTS_DIR
. "${TESTS_DIR}/helpers/test-helper.sh"
. "${REPO_DIR:-.}/scripts/common/filesystem.sh"

# filesystem.sh calls run_as_su for unwritable targets; tests must
# never escalate privileges (no sudo/su password prompts).
run_as_su() {
    "${@}"
}

test_repo_dir_resolution() {
    local EXPECTED_REPO_DIR
    EXPECTED_REPO_DIR="$(cd -P "${TESTS_DIR}/.." && pwd)"

    assert_equals "${EXPECTED_REPO_DIR}" "${REPO_DIR}" "REPO_DIR resolved from tests/"
    assert_file_exists "${REPO_SCRIPTS_COMMON_DIR}/filesystem.sh" "common dir points at real modules"
}

test_does_directory_exist() {
    mkdir -p "${TEST_TEMP_DIR}/present"

    assert_true "existing directory is found" does_directory_exist "${TEST_TEMP_DIR}/present"
    assert_false "missing directory is not found" does_directory_exist "${TEST_TEMP_DIR}/absent"
}

test_does_file_exist() {
    printf 'content\n' > "${TEST_TEMP_DIR}/present.txt"

    assert_true "existing file is found" does_file_exist "${TEST_TEMP_DIR}/present.txt"
    assert_false "missing file is not found" does_file_exist "${TEST_TEMP_DIR}/absent.txt"
    assert_false "directory is not a file" does_file_exist "${TEST_TEMP_DIR}"
}

test_does_bin_exist() {
    local BIN_DIR="${TEST_TEMP_DIR}/bin"
    mkdir -p "${BIN_DIR}"
    printf '#!/bin/sh\nexit 0\n' > "${BIN_DIR}/dummy-binary"
    chmod +x "${BIN_DIR}/dummy-binary"

    local OLD_PATH="${PATH}"
    PATH="${BIN_DIR}:${OLD_PATH}"
    assert_true "binary on PATH is found" does_bin_exist dummy-binary
    assert_false "unknown binary is not found" does_bin_exist dummy-binary-that-does-not-exist
    PATH="${OLD_PATH}"
}

test_create_directory() {
    local TARGET="${TEST_TEMP_DIR}/nested/deeper/dir"

    create_directory "${TARGET}"

    assert_dir_exists "${TARGET}" "create_directory creates nested directories"

    create_directory "${TARGET}"
    assert_dir_exists "${TARGET}" "create_directory is idempotent"
}

test_create_file() {
    local TARGET="${TEST_TEMP_DIR}/nested/file.txt"

    create_file "${TARGET}"

    assert_file_exists "${TARGET}" "create_file creates the file and its parent"

    printf 'preserved\n' > "${TARGET}"
    create_file "${TARGET}"
    assert_equals 'preserved' "$(cat "${TARGET}")" "create_file does not truncate an existing file"
}

test_create_symlink() {
    local SOURCE_FILE="${TEST_TEMP_DIR}/source.txt"
    local LINK_PATH="${TEST_TEMP_DIR}/link.txt"
    printf 'content\n' > "${SOURCE_FILE}"

    create_symlink "${SOURCE_FILE}" "${LINK_PATH}"

    assert_equals "${SOURCE_FILE}" "$(readlink "${LINK_PATH}")" "create_symlink creates the link"

    create_symlink "${SOURCE_FILE}" "${LINK_PATH}"
    assert_equals "${SOURCE_FILE}" "$(readlink "${LINK_PATH}")" "create_symlink is idempotent"
}

test_get_symlink_target() {
    local SOURCE_FILE="${TEST_TEMP_DIR}/source.txt"
    local LINK_PATH="${TEST_TEMP_DIR}/link.txt"
    printf 'content\n' > "${SOURCE_FILE}"
    ln -s "${SOURCE_FILE}" "${LINK_PATH}"

    assert_equals "${SOURCE_FILE}" "$(get_symlink_target "${LINK_PATH}")" "absolute symlink resolves to its target"
    assert_equals "${TEST_TEMP_DIR}/plain.txt" "$(get_symlink_target "${TEST_TEMP_DIR}/plain.txt")" "non-symlink path is returned unchanged"
}

test_read_file_and_append_line() {
    local TARGET="${TEST_TEMP_DIR}/file.txt"
    printf 'first\n' > "${TARGET}"

    assert_equals 'first' "$(read_file "${TARGET}")" "read_file reads a readable file"

    append_line "${TARGET}" 'second'
    assert_equals 'first
second' "$(cat "${TARGET}")" "append_line appends a line"
}

test_get_file_checksum() {
    local TARGET="${TEST_TEMP_DIR}/file.txt"
    printf 'content\n' > "${TARGET}"

    local EXPECTED_CHECKSUM
    EXPECTED_CHECKSUM="$(sha512sum "${TARGET}" | awk '{print $1}')"

    assert_equals "${EXPECTED_CHECKSUM}" "$(get_file_checksum "${TARGET}")" "checksum matches sha512sum"
}

test_does_any_file_or_dir_exist() {
    printf 'content\n' > "${TEST_TEMP_DIR}/present.txt"

    assert_true "one existing path among many is found" does_any_file_or_dir_exist "${TEST_TEMP_DIR}/absent" "${TEST_TEMP_DIR}/present.txt"
    assert_false "no existing path is not found" does_any_file_or_dir_exist "${TEST_TEMP_DIR}/absent-one" "${TEST_TEMP_DIR}/absent-two"
}

test_does_file_need_updating() {
    local SOURCE_FILE="${TEST_TEMP_DIR}/source.txt"
    local TARGET_FILE="${TEST_TEMP_DIR}/target.txt"
    printf 'same\n' > "${SOURCE_FILE}"
    printf 'same\n' > "${TARGET_FILE}"

    assert_false "identical files do not need updating" does_file_need_updating "${SOURCE_FILE}" "${TARGET_FILE}"

    printf 'different\n' > "${TARGET_FILE}"
    assert_true "different files need updating" does_file_need_updating "${SOURCE_FILE}" "${TARGET_FILE}"

    rm -f "${TARGET_FILE}"
    assert_true "missing target needs updating" does_file_need_updating "${SOURCE_FILE}" "${TARGET_FILE}"
}

test_update_file_if_distinct() {
    local SOURCE_FILE="${TEST_TEMP_DIR}/source.txt"
    local TARGET_FILE="${TEST_TEMP_DIR}/target.txt"
    printf 'new content\n' > "${SOURCE_FILE}"
    printf 'old content\n' > "${TARGET_FILE}"

    update_file_if_distinct "${SOURCE_FILE}" "${TARGET_FILE}"
    assert_equals 'new content' "$(cat "${TARGET_FILE}")" "distinct target is overwritten"

    local MTIME_BEFORE
    MTIME_BEFORE="$(stat -c %Y "${TARGET_FILE}")"
    update_file_if_distinct "${SOURCE_FILE}" "${TARGET_FILE}"
    assert_equals "${MTIME_BEFORE}" "$(stat -c %Y "${TARGET_FILE}")" "identical target is left untouched"
}

test_remove() {
    local TARGET_DIR="${TEST_TEMP_DIR}/to-remove"
    mkdir -p "${TARGET_DIR}"
    printf 'content\n' > "${TARGET_DIR}/file.txt"

    remove "${TARGET_DIR}"
    assert_file_absent "${TARGET_DIR}" "remove deletes a directory tree"
}

test_remove_dir_if_empty() {
    local EMPTY_DIR="${TEST_TEMP_DIR}/empty"
    local FULL_DIR="${TEST_TEMP_DIR}/full"
    mkdir -p "${EMPTY_DIR}" "${FULL_DIR}"
    printf 'content\n' > "${FULL_DIR}/file.txt"

    remove_dir_if_empty "${EMPTY_DIR}"
    assert_file_absent "${EMPTY_DIR}" "empty directory is removed"

    remove_dir_if_empty "${FULL_DIR}"
    assert_dir_exists "${FULL_DIR}" "non-empty directory is kept"
}

test_begin
run_test "REPO_DIR resolution" test_repo_dir_resolution
run_test "does_directory_exist" test_does_directory_exist
run_test "does_file_exist" test_does_file_exist
run_test "does_bin_exist" test_does_bin_exist
run_test "create_directory" test_create_directory
run_test "create_file" test_create_file
run_test "create_symlink" test_create_symlink
run_test "get_symlink_target" test_get_symlink_target
run_test "read_file and append_line" test_read_file_and_append_line
run_test "get_file_checksum" test_get_file_checksum
run_test "does_any_file_or_dir_exist" test_does_any_file_or_dir_exist
run_test "does_file_need_updating" test_does_file_need_updating
run_test "update_file_if_distinct" test_update_file_if_distinct
run_test "remove" test_remove
run_test "remove_dir_if_empty" test_remove_dir_if_empty
test_end
