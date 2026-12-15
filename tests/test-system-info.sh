#!/bin/sh
# Unit tests for scripts/common/system-info.sh
#
# system-info.sh runs detection at source time, so this file stubs
# the system probes (PATH binaries and ROOT_* paths) before sourcing
# it. The exported variables planted by the detection block are
# asserted as the outputs under test.
set -u

: "${TESTS_DIR:=$(cd -P "$(dirname "$0")" && pwd)}"
export TESTS_DIR
. "${TESTS_DIR}/helpers/test-helper.sh"

# --- Stubs planted before sourcing system-info.sh -------------------
# uname: Linux, kernel without raspberry/WSL markers.
STUB_BIN_DIR="$(mktemp -d "${TMPDIR:-/tmp}/linux-setup-script-stubs.XXXXXXXX")"
trap 'rm -rf "${STUB_BIN_DIR}"' EXIT INT TERM

printf '%s\n' \
    '#!/bin/sh' \
    'case "$*" in' \
    '    "-m") echo x86_64 ;;' \
    '    "-r") echo 6.0.0-test ;;' \
    '    "-a") echo "Linux testhost 6.0.0-test x86_64 GNU/Linux" ;;' \
    '    *) echo Linux ;;' \
    'esac' \
    > "${STUB_BIN_DIR}/uname"
chmod +x "${STUB_BIN_DIR}/uname"

# lscpu: used as the fallback for architecture and CPU model.
printf '%s\n' \
    '#!/bin/sh' \
    'printf "%s\n" "Architecture: x86_64" "Model name: TestCPU 8-Core Processor"' \
    > "${STUB_BIN_DIR}/lscpu"
chmod +x "${STUB_BIN_DIR}/lscpu"

printf '%s\n' \
    '#!/bin/sh' \
    'echo "Test PC"' \
    > "${STUB_BIN_DIR}/dmidecode"
chmod +x "${STUB_BIN_DIR}/dmidecode"

PATH="${STUB_BIN_DIR}:${PATH}"
export PATH

# Device model must be set before get_chassis_type runs at source time.
DEVICE_MODEL='Test PC'
export DEVICE_MODEL

. "${REPO_DIR:-.}/scripts/common/filesystem.sh"

# Tests must never escalate privileges (no sudo/su password prompts).
run_as_su() {
    "${@}"
}

HAS_SU_PRIVILEGES=true
ROOT_ETC="${STUB_BIN_DIR}/etc"
export ROOT_ETC
# system-info.sh reads these under set -u; point them at stub dirs.
ROOT_PROC="${STUB_BIN_DIR}/proc"
ROOT_SYS_PCI_DEVICES="${STUB_BIN_DIR}/sys/bus/pci/devices"
mkdir -p "${ROOT_PROC}" "${ROOT_SYS_PCI_DEVICES}"
export ROOT_PROC ROOT_SYS_PCI_DEVICES
mkdir -p "${ROOT_ETC}"
printf '%s\n' 'ID=arch' 'NAME="Arch Linux"' 'PRETTY_NAME="Arch Linux"' > "${ROOT_ETC}/os-release"

. "${REPO_DIR:-.}/scripts/common/system-info.sh"

# system-info.sh re-sources common.sh, restoring the real run_as_su
# (which would invoke sudo). Restub it and disable the privilege flag
# so any later call fails closed instead of prompting.
run_as_su() {
    "${@}"
}
HAS_SU_PRIVILEGES=false

# --- Tests ----------------------------------------------------------

test_distro_detection_from_os_release() {
    assert_equals 'Arch Linux' "${DISTRO}" "DISTRO from ID=arch"
    assert_equals 'Arch' "${DISTRO_FAMILY}" "DISTRO_FAMILY for Arch"
    assert_equals 'Linux' "${OS}" "OS for Arch"
}

test_get_arch_family_mapping() {
    assert_equals 'x86' "$(get_arch_family x86_64)" "x86_64 is x86 family"
    assert_equals 'x86' "$(get_arch_family i686)" "i686 is x86 family"
    assert_equals 'arm' "$(get_arch_family aarch64)" "aarch64 is arm family"
    assert_equals 'arm' "$(get_arch_family armv7l)" "armv7l is arm family"
    assert_equals '' "$(get_arch_family unknownarch)" "unknown arch has no family"
}

test_get_arch_uses_uname() {
    assert_equals 'x86_64' "$(get_arch)" "get_arch returns uname -m"
}

test_get_cpu_vendor_from_line() {
    assert_equals 'AMD' "$(get_cpu_vendor_from_line 'AMD Ryzen 7 5800X')" "AMD vendor"
    assert_equals 'Intel' "$(get_cpu_vendor_from_line 'Intel Core i7-12700')" "Intel vendor"
    assert_equals 'Broadcom' "$(get_cpu_vendor_from_line 'Broadcom BCM2711')" "Broadcom vendor"
    assert_equals '' "$(get_cpu_vendor_from_line 'UnknownVendor CPU')" "unknown vendor is empty"
}

test_get_cpu_model_from_lscpu() {
    # get_cpu_model also reads /proc/cpuinfo via ROOT_PROC when set;
    # point it at an empty stub dir so lscpu is the only source.
    local OLD_ROOT_PROC="${ROOT_PROC}"
    ROOT_PROC="${TEST_TEMP_DIR}/proc"
    mkdir -p "${ROOT_PROC}"

    assert_equals 'TestCPU' "$(get_cpu_model)" "trailing core/processor words are stripped"

    ROOT_PROC="${OLD_ROOT_PROC}"
}

test_get_screen_width_known_device() {
    local OLD_DEVICE_MODEL="${DEVICE_MODEL}"
    DEVICE_MODEL='Steam Deck'
    assert_equals '1280' "$(get_screen_width)" "Steam Deck width"
    assert_equals '800' "$(get_screen_height)" "Steam Deck height"
    DEVICE_MODEL="${OLD_DEVICE_MODEL}"
}

test_get_screen_width_no_display() {
    local OLD_DEVICE_MODEL="${DEVICE_MODEL}"
    local OLD_DISPLAY="${DISPLAY:-unset}"
    local OLD_SESSION_TYPE="${XDG_SESSION_TYPE:-unset}"
    DEVICE_MODEL='Test PC'
    unset XDG_SESSION_TYPE
    DISPLAY=''
    export DISPLAY
    assert_equals '0' "$(get_screen_width)" "no display server gives width 0"
    if [ "${OLD_DISPLAY}" = 'unset' ]; then unset DISPLAY; else DISPLAY="${OLD_DISPLAY}"; export DISPLAY; fi
    if [ "${OLD_SESSION_TYPE}" != 'unset' ]; then XDG_SESSION_TYPE="${OLD_SESSION_TYPE}"; export XDG_SESSION_TYPE; fi
    DEVICE_MODEL="${OLD_DEVICE_MODEL}"
}

test_get_display_server() {
    local OLD_SESSION_TYPE="${XDG_SESSION_TYPE:-unset}"
    local OLD_DISPLAY="${DISPLAY:-unset}"
    local OLD_WAYLAND="${WAYLAND_DISPLAY:-unset}"

    XDG_SESSION_TYPE='wayland'
    assert_equals 'wayland' "$(get_display_server)" "XDG_SESSION_TYPE wins"

    unset XDG_SESSION_TYPE
    WAYLAND_DISPLAY='wayland-1'
    assert_equals 'wayland' "$(get_display_server)" "WAYLAND_DISPLAY fallback"

    unset WAYLAND_DISPLAY
    DISPLAY=':0'
    assert_equals 'x11' "$(get_display_server)" "DISPLAY fallback"

    unset DISPLAY
    assert_equals 'unknown' "$(get_display_server)" "no session variables gives unknown"

    if [ "${OLD_SESSION_TYPE}" != 'unset' ]; then XDG_SESSION_TYPE="${OLD_SESSION_TYPE}"; export XDG_SESSION_TYPE; fi
    if [ "${OLD_DISPLAY}" != 'unset' ]; then DISPLAY="${OLD_DISPLAY}"; export DISPLAY; fi
    if [ "${OLD_WAYLAND}" != 'unset' ]; then WAYLAND_DISPLAY="${OLD_WAYLAND}"; export WAYLAND_DISPLAY; fi
}

test_get_os_language_fallback() {
    local OLD_ROOT_ETC="${ROOT_ETC}"
    ROOT_ETC="${TEST_TEMP_DIR}/etc"
    mkdir -p "${ROOT_ETC}"

    assert_equals 'en_GB' "$(get_os_language)" "missing locale.conf falls back to en_GB"

    printf '%s\n' 'LANG=ro_RO.UTF-8' > "${ROOT_ETC}/locale.conf"
    assert_equals 'ro_RO' "$(get_os_language)" "LANG is parsed without the codeset"

    ROOT_ETC="${OLD_ROOT_ETC}"
}

test_uptime_text_formatting() {
    # get_uptime_text reads ${ROOT_PROC}/uptime through
    # get_uptime_seconds; stub the file with a fixed value.
    local OLD_ROOT_PROC="${ROOT_PROC}"
    ROOT_PROC="${TEST_TEMP_DIR}/proc"
    mkdir -p "${ROOT_PROC}"

    printf '90061.5 100.0\n' > "${ROOT_PROC}/uptime"
    assert_equals '90061' "$(get_uptime_seconds)" "uptime seconds are the integer part"
    assert_equals '1 day, 1 hour, 1 minute, 1 second' "$(get_uptime_text)" "90061s formats as 1d 1h 1m 1s"

    printf '172800 100.0\n' > "${ROOT_PROC}/uptime"
    assert_equals '2 days' "$(get_uptime_text)" "172800s formats as 2 days"

    printf '0 0.0\n' > "${ROOT_PROC}/uptime"
    assert_equals '' "$(get_uptime_text)" "zero uptime formats as empty"

    ROOT_PROC="${OLD_ROOT_PROC}"
}

test_gpu_has_optimus_support() {
    local OLD_GPU_FAMILY="${GPU_FAMILY:-unset}"
    local OLD_GPU_MODEL="${GPU_MODEL:-unset}"

    GPU_FAMILY='Nvidia'
    GPU_MODEL='GeForce 610M'
    assert_true "GeForce 610M has Optimus" gpu_has_optimus_support

    GPU_MODEL='GeForce RTX 4070'
    assert_false "other Nvidia GPUs are not flagged" gpu_has_optimus_support

    GPU_FAMILY='AMD'
    assert_false "non-Nvidia GPUs are not flagged" gpu_has_optimus_support

    if [ "${OLD_GPU_FAMILY}" = 'unset' ]; then unset GPU_FAMILY; else GPU_FAMILY="${OLD_GPU_FAMILY}"; fi
    if [ "${OLD_GPU_MODEL}" = 'unset' ]; then unset GPU_MODEL; else GPU_MODEL="${OLD_GPU_MODEL}"; fi
}

test_is_distro_immutable() {
    local OLD_DISTRO="${DISTRO:-unset}"

    DISTRO='SteamOS'
    assert_true "SteamOS is immutable" is_distro_immutable

    DISTRO='Arch Linux'
    assert_false "Arch Linux is not immutable" is_distro_immutable

    if [ "${OLD_DISTRO}" = 'unset' ]; then unset DISTRO; else DISTRO="${OLD_DISTRO}"; fi
}

test_begin
run_test "distro detection from os-release" test_distro_detection_from_os_release
run_test "get_arch_family mapping" test_get_arch_family_mapping
run_test "get_arch uses uname" test_get_arch_uses_uname
run_test "get_cpu_vendor_from_line" test_get_cpu_vendor_from_line
run_test "get_cpu_model from lscpu stub" test_get_cpu_model_from_lscpu
run_test "get_screen_width known device" test_get_screen_width_known_device
run_test "get_screen_width without display" test_get_screen_width_no_display
run_test "get_display_server fallbacks" test_get_display_server
run_test "get_os_language fallback and parsing" test_get_os_language_fallback
run_test "get_uptime_text formatting" test_uptime_text_formatting
run_test "gpu_has_optimus_support" test_gpu_has_optimus_support
run_test "is_distro_immutable" test_is_distro_immutable
test_end
