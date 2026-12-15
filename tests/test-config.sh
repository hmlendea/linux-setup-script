#!/bin/sh
# Unit tests for scripts/common/config.sh
set -u

: "${TESTS_DIR:=$(cd -P "$(dirname "$0")" && pwd)}"
export TESTS_DIR
. "${TESTS_DIR}/helpers/test-helper.sh"
. "${REPO_DIR:-.}/scripts/common/filesystem.sh"
. "${REPO_DIR:-.}/scripts/common/common.sh"

# config.sh helpers call run_as_su; tests must never escalate
# privileges (no sudo/su password prompts).
run_as_su() {
    "${@}"
}

. "${REPO_DIR:-.}/scripts/common/config.sh"

# config.sh re-sources common.sh, restoring the real run_as_su.
run_as_su() {
    "${@}"
}
HAS_SU_PRIVILEGES=false

test_is_value_string() {
    assert_true "plain text is a string" is_value_string 'hello world'
    assert_true "path is a string" is_value_string '/usr/bin/example'
    assert_false "digits are not a string" is_value_string '42'
    assert_false "dotted number is not a string" is_value_string '1.2.3'
    assert_false "uint values are not strings" is_value_string 'uint32 42'
    assert_false "true is not a string" is_value_string 'true'
    assert_false "false is not a string" is_value_string 'false'
    assert_false "bracketed version list is not a string" is_value_string '[1, 2]'
}

test_get_config_value() {
    local CONFIG_FILE="${TEST_TEMP_DIR}/app.conf"
    printf '%s\n' 'key=value' 'spaced = spaced value ' 'other=other' > "${CONFIG_FILE}"

    assert_equals 'value' "$(get_config_value "${CONFIG_FILE}" key)" "plain key"
    assert_equals 'spaced value' "$(get_config_value "${CONFIG_FILE}" spaced)" "whitespace around separator is trimmed"
    assert_equals '' "$(get_config_value "${CONFIG_FILE}" missing)" "missing key yields empty output"
}

test_set_ini_config_value_updates_existing() {
    local CONFIG_FILE="${TEST_TEMP_DIR}/app.conf"
    printf '%s\n' 'key=old' > "${CONFIG_FILE}"

    set_ini_config_value "${CONFIG_FILE}" key new

    assert_equals 'new' "$(get_config_value "${CONFIG_FILE}" key)" "existing key is updated in place"
}

test_set_ini_config_value_appends_missing() {
    local CONFIG_FILE="${TEST_TEMP_DIR}/app.conf"
    printf '%s\n' 'other=other' > "${CONFIG_FILE}"

    set_ini_config_value "${CONFIG_FILE}" key value

    assert_equals 'value' "$(get_config_value "${CONFIG_FILE}" key)" "missing key is appended"
    assert_equals 'other' "$(get_config_value "${CONFIG_FILE}" other)" "existing keys are preserved"
}

test_set_ini_config_value_quotes_value_with_space() {
    local CONFIG_FILE="${TEST_TEMP_DIR}/app.conf"
    : > "${CONFIG_FILE}"

    set_ini_config_value "${CONFIG_FILE}" key 'two words'

    assert_file_contains "${CONFIG_FILE}" "key='two words'" "value containing spaces is quoted"
}

test_set_ini_config_value_is_idempotent() {
    local CONFIG_FILE="${TEST_TEMP_DIR}/app.conf"
    printf '%s\n' 'key=value' > "${CONFIG_FILE}"

    set_ini_config_value "${CONFIG_FILE}" key value

    assert_equals '1' "$(grep -c '^key=' "${CONFIG_FILE}")" "setting the same value adds no duplicate line"
}

test_set_ini_config_value_with_section_appends_inside_section() {
    local CONFIG_FILE="${TEST_TEMP_DIR}/app.conf"
    printf '%s\n' '[first]' 'a=1' '[second]' 'b=2' > "${CONFIG_FILE}"

    set_ini_config_value --section first "${CONFIG_FILE}" c 3

    assert_equals '3' "$(get_config_value "${CONFIG_FILE}" c)" "value is readable back"
    assert_equals '1' "$(get_config_value "${CONFIG_FILE}" a)" "section content is preserved"

    local INSERT_LINE
    INSERT_LINE="$(grep -n '^c=' "${CONFIG_FILE}" | cut -d: -f1)"
    local SECOND_SECTION_LINE
    SECOND_SECTION_LINE="$(grep -n '^\[second\]$' "${CONFIG_FILE}" | cut -d: -f1)"
    if [ "${INSERT_LINE}" -ge "${SECOND_SECTION_LINE}" ]; then
        printf '    key was inserted outside its section (line %s, next section at %s)\n' "${INSERT_LINE}" "${SECOND_SECTION_LINE}"
        return 1
    fi
}

test_set_ini_config_value_creates_missing_section() {
    local CONFIG_FILE="${TEST_TEMP_DIR}/app.conf"
    printf '%s\n' '[existing]' 'a=1' > "${CONFIG_FILE}"

    set_ini_config_value --section newsection "${CONFIG_FILE}" key value

    assert_file_contains "${CONFIG_FILE}" '[newsection]' "missing section header is created"
    assert_equals 'value' "$(get_config_value "${CONFIG_FILE}" key)" "value is readable back"
}

test_set_config_values_pairs() {
    # set_config_value returns early when the file does not exist, and
    # set_config_values rejects odd argument counts by calling exit 1,
    # so this test must run in a subshell (run_test already does).
    local CONFIG_FILE="${TEST_TEMP_DIR}/app.conf"
    printf '%s\n' 'one=1' > "${CONFIG_FILE}"

    set_config_values "${CONFIG_FILE}" one uno two dos

    assert_equals 'uno' "$(get_config_value "${CONFIG_FILE}" one)" "first pair"
    assert_equals 'dos' "$(get_config_value "${CONFIG_FILE}" two)" "second pair"
}

test_set_json_property_string_value() {
    command -v jq >/dev/null 2>&1 || return 0

    local JSON_FILE="${TEST_TEMP_DIR}/settings.json"
    printf '%s\n' '{"existing": "value"}' > "${JSON_FILE}"

    set_json_property "${JSON_FILE}" newkey 'John Doe'
    set_json_property "${JSON_FILE}" existing 'Jane Doe'

    assert_equals '"John Doe"' "$(jq '.newkey' "${JSON_FILE}")" "string property is added"
    assert_equals '"Jane Doe"' "$(jq '.existing' "${JSON_FILE}")" "string property is updated"
}

test_set_json_property_numeric_value() {
    command -v jq >/dev/null 2>&1 || return 0

    local JSON_FILE="${TEST_TEMP_DIR}/settings.json"
    printf '%s\n' '{"count": 1}' > "${JSON_FILE}"

    set_json_property "${JSON_FILE}" count 42

    assert_equals '42' "$(jq '.count' "${JSON_FILE}")" "numeric property is updated without quotes"
}

test_get_launcher_entry_section_bounds() {
    local DESKTOP_FILE="${TEST_TEMP_DIR}/app.desktop"
    printf '%s\n' '[Desktop Entry]' 'Name=Example' 'Exec=example' '[Desktop Action New]' 'Name=New' > "${DESKTOP_FILE}"

    assert_equals '1 3' "$(get_launcher_entry_section_bounds "${DESKTOP_FILE}" 'Desktop Entry')" "first section bounds"
    assert_equals '4 5' "$(get_launcher_entry_section_bounds "${DESKTOP_FILE}" 'Desktop Action New')" "last section bounds"
    assert_equals '' "$(get_launcher_entry_section_bounds "${DESKTOP_FILE}" 'Missing Section')" "missing section yields no bounds"
}

test_set_launcher_entry() {
    local DESKTOP_FILE="${TEST_TEMP_DIR}/app.desktop"
    printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=Old' 'Exec=example' > "${DESKTOP_FILE}"
    chmod +x "${DESKTOP_FILE}"

    set_launcher_entry "${DESKTOP_FILE}" Name 'New Name'

    assert_file_contains "${DESKTOP_FILE}" 'Name=New Name' "entry value is updated"
    assert_equals '1' "$(grep -c '^Name=New Name$' "${DESKTOP_FILE}")" "entry is not duplicated"

    set_launcher_entry "${DESKTOP_FILE}" Name 'New Name'
    assert_equals '1' "$(grep -c '^Name=New Name$' "${DESKTOP_FILE}")" "setting the same value is idempotent"
}

test_create_launcher() {
    local LAUNCHER_FILE="${TEST_TEMP_DIR}/my-test-app.desktop"

    create_launcher "${LAUNCHER_FILE}"

    assert_file_exists "${LAUNCHER_FILE}" "launcher file is created"
    assert_file_contains "${LAUNCHER_FILE}" '[Desktop Entry]' "launcher has a desktop entry section"
    assert_file_contains "${LAUNCHER_FILE}" 'Name=My Test App' "launcher name is derived from the file name"

    printf 'custom\n' > "${LAUNCHER_FILE}"
    create_launcher "${LAUNCHER_FILE}"
    assert_equals 'custom' "$(cat "${LAUNCHER_FILE}")" "existing launcher is not overwritten"
}

test_begin
run_test "is_value_string classification" test_is_value_string
run_test "get_config_value" test_get_config_value
run_test "set_ini_config_value updates existing key" test_set_ini_config_value_updates_existing
run_test "set_ini_config_value appends missing key" test_set_ini_config_value_appends_missing
run_test "set_ini_config_value quotes values with spaces" test_set_ini_config_value_quotes_value_with_space
run_test "set_ini_config_value is idempotent" test_set_ini_config_value_is_idempotent
run_test "set_ini_config_value inserts inside a section" test_set_ini_config_value_with_section_appends_inside_section
run_test "set_ini_config_value creates a missing section" test_set_ini_config_value_creates_missing_section
run_test "set_config_values applies pairs" test_set_config_values_pairs
run_test "set_json_property string value" test_set_json_property_string_value
run_test "set_json_property numeric value" test_set_json_property_numeric_value
run_test "get_launcher_entry_section_bounds" test_get_launcher_entry_section_bounds
run_test "set_launcher_entry" test_set_launcher_entry
run_test "create_launcher" test_create_launcher
test_end
