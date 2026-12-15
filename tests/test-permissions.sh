#!/bin/sh
# Unit tests for scripts/common/permissions.sh.
#
# The flatpak and Android probes are stubbed in a directory prepended
# to PATH; metadata files live under stub roots so no real system
# state is touched. run_as_su is stubbed to exec directly because
# the WRITE paths in permissions.sh need a working sed.
set -u

: "${TESTS_DIR:=$(cd -P "$(dirname "$0")" && pwd)}"
export TESTS_DIR
. "${TESTS_DIR}/helpers/test-helper.sh"

STUB_BIN_DIR="$(mktemp -d "${TMPDIR:-/tmp}/linux-setup-script-stubs.XXXXXXXX")"
trap 'rm -rf "${STUB_BIN_DIR}"' EXIT INT TERM
export STUB_BIN_DIR

# Canned flatpak permission-show output, keyed by arguments in the file.
printf '%s\n' \
    'devices camera org.example.App user' \
    'devices microphone org.example.App user' \
    'location location org.example.App user' \
    > "${STUB_BIN_DIR}/flatpak-permissions.txt"

printf '%s\n' \
    '#!/bin/sh' \
    'printf "%s\n" "$@" >> "${STUB_BIN_DIR}/flatpak.calls"' \
    'case "$*" in' \
    '    permission-show\ *) cat "${STUB_BIN_DIR}/flatpak-permissions.txt" ;;' \
    '    permission-set\ *) printf "%s\n" "$@" > "${STUB_BIN_DIR}/permission-set.calls" ;;' \
    'esac' \
    > "${STUB_BIN_DIR}/flatpak"
chmod +x "${STUB_BIN_DIR}/flatpak"

printf '%s\n' \
    '#!/bin/sh' \
    'printf "%s\n" "$@" >> "${STUB_BIN_DIR}/dumpsys.calls"' \
    'case "$*" in' \
    '    *granted-pkg*) printf "%s\n" "android.permission.CAMERA: granted=true"' \
    'esac' \
    > "${STUB_BIN_DIR}/dumpsys"
chmod +x "${STUB_BIN_DIR}/dumpsys"

PATH="${STUB_BIN_DIR}:${PATH}"
export PATH

. "${REPO_DIR:-.}/scripts/common/filesystem.sh"

# run_as_su would escalate through sudo; exec directly instead.
run_as_su() {
    "${@}"
}

# TEST_TEMP_DIR is created per-test by the harness, so use a
# dedicated stub root here instead of deriving from it.
TEST_ROOT_VAR_LIB="${STUB_BIN_DIR}/varlib"
TEST_XDG_DATA_HOME="${STUB_BIN_DIR}/xdg-data"
ROOT_VAR_LIB="${TEST_ROOT_VAR_LIB}"
XDG_DATA_HOME="${TEST_XDG_DATA_HOME}"
export ROOT_VAR_LIB XDG_DATA_HOME

. "${REPO_DIR:-.}/scripts/common/permissions.sh"

# --- Tests ----------------------------------------------------------

test_get_flatpak_metadata_value() {
    local METADATA_FILE="${TEST_TEMP_DIR}/metadata"
    printf '%s\n' '[Application]' 'name=org.example.App' 'shared=network;ipc;' > "${METADATA_FILE}"

    assert_equals 'org.example.App' "$(get_flatpak_metadata_value "${METADATA_FILE}" name)" "name field"
    assert_equals 'network;ipc;' "$(get_flatpak_metadata_value "${METADATA_FILE}" shared)" "shared field"
    assert_equals '' "$(get_flatpak_metadata_value "${METADATA_FILE}" missing)" "missing field is empty"
    assert_false "missing file returns failure" get_flatpak_metadata_value "${TEST_TEMP_DIR}/absent" name
}

test_get_flatpak_permission() {
    assert_equals 'user' "$(get_flatpak_permission org.example.App devices camera)" "camera permission row"
    assert_equals '' "$(get_flatpak_permission org.example.App devices missing)" "unknown object is empty"
}

test_set_flatpak_permission_converts_boolean() {
    rm -f "${STUB_BIN_DIR}/permission-set.calls"

    set_flatpak_permission org.example.App devices camera true

    assert_file_contains "${STUB_BIN_DIR}/permission-set.calls" 'devices' "table passed through"
    assert_file_contains "${STUB_BIN_DIR}/permission-set.calls" 'camera' "object passed through"
    assert_file_contains "${STUB_BIN_DIR}/permission-set.calls" 'yes' "true converts to yes"
}

test_set_flatpak_permission_location_mapping() {
    rm -f "${STUB_BIN_DIR}/permission-set.calls"

    set_flatpak_permission org.example.App location location true
    assert_file_contains "${STUB_BIN_DIR}/permission-set.calls" 'EXACT,0' "location true maps to EXACT,0"

    rm -f "${STUB_BIN_DIR}/permission-set.calls"
    set_flatpak_permission org.example.App location location false
    assert_file_contains "${STUB_BIN_DIR}/permission-set.calls" 'NONE,0' "location false maps to NONE,0"
}

test_get_and_set_flatpak_shared() {
    local SYSTEM_METADATA="${ROOT_VAR_LIB}/flatpak/app/org.example.App/current/active/metadata"
    mkdir -p "$(dirname "${SYSTEM_METADATA}")"
    printf '%s\n' '[Application]' 'shared=ipc;' > "${SYSTEM_METADATA}"

    assert_true "ipc is shared" get_flatpak_shared org.example.App ipc
    assert_false "network is not shared yet" get_flatpak_shared org.example.App network

    set_flatpak_shared org.example.App network true

    assert_true "network added" get_flatpak_shared org.example.App network
    assert_file_contains "${SYSTEM_METADATA}" 'shared=network;ipc;' "metadata rewritten with new shared object"

    set_flatpak_shared org.example.App network true
    assert_equals '1' "$(grep -c 'shared=network;' "${SYSTEM_METADATA}")" "re-setting is idempotent"

    set_flatpak_shared org.example.App network false
    assert_equals 'ipc;' "$(get_flatpak_metadata_value "${SYSTEM_METADATA}" shared)" "shared object is removed"
}

test_get_android_permission() {
    assert_equals 'true' "$(get_android_permission granted-pkg android.permission.CAMERA)" "granted permission parses to true"
    assert_equals 'false' "$(get_android_permission denied-pkg android.permission.CAMERA)" "unknown package parses to false"
}

test_begin
run_test "get_flatpak_metadata_value" test_get_flatpak_metadata_value
run_test "get_flatpak_permission" test_get_flatpak_permission
run_test "set_flatpak_permission converts booleans" test_set_flatpak_permission_converts_boolean
run_test "set_flatpak_permission location mapping" test_set_flatpak_permission_location_mapping
run_test "get/set_flatpak_shared" test_get_and_set_flatpak_shared
run_test "get_android_permission" test_get_android_permission
test_end
