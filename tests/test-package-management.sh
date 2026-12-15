#!/bin/sh
# Unit tests for scripts/common/package-management.sh.
#
# The module sources system-info.sh at load time, so the detection
# block is neutralised by pre-setting DISTRO_FAMILY (its guard
# variable) and the ROOT_* stub paths. Package-manager binaries are
# stubbed in a directory prepended to PATH; the real ones are never
# invoked because the stubs record their arguments and replay canned
# output instead.
set -u

: "${TESTS_DIR:=$(cd -P "$(dirname "$0")" && pwd)}"
export TESTS_DIR
. "${TESTS_DIR}/helpers/test-helper.sh"

STUB_BIN_DIR="$(mktemp -d "${TMPDIR:-/tmp}/linux-setup-script-stubs.XXXXXXXX")"
trap 'rm -rf "${STUB_BIN_DIR}"' EXIT INT TERM
export STUB_BIN_DIR

printf '%s\n' \
    '#!/bin/sh' \
    'printf "%s\n" "$@" >> "${STUB_BIN_DIR}/pacman.calls"' \
    'case "$*" in' \
    '    "-Q") printf "%s\n" "installed-pkg 1.0-1" "other-pkg 2.0-1" ;;' \
    '    "-Qi installed-pkg") printf "%s\n" "Required By : other-pkg" ;;' \
    '    "-Qi orphan-pkg") printf "%s\n" "Required By : None" ;;' \
    'esac' \
    > "${STUB_BIN_DIR}/pacman"
chmod +x "${STUB_BIN_DIR}/pacman"

printf '%s\n' \
    '#!/bin/sh' \
    'printf "%s\n" "$@" >> "${STUB_BIN_DIR}/apt.calls"' \
    'case "$*" in' \
    '    "policy installed-pkg") printf "%s\n" "installed-pkg:" "  Installed: 1.0-1" ;;' \
    '    *) printf "%s\n" "unknown-pkg:" "  Installed: (none)" ;;' \
    'esac' \
    > "${STUB_BIN_DIR}/apt-cache"
chmod +x "${STUB_BIN_DIR}/apt-cache"

printf '%s\n' \
    '#!/bin/sh' \
    'printf "%s\n" "$@" >> "${STUB_BIN_DIR}/flatpak.calls"' \
    'case "$*" in' \
    '    "list --columns=application") printf "%s\n" "org.example.App" ;;' \
    '    "list --columns=application,branch") printf "%s\n" "org.example.App stable" ;;' \
    'esac' \
    > "${STUB_BIN_DIR}/flatpak"
chmod +x "${STUB_BIN_DIR}/flatpak"

printf '%s\n' \
    '#!/bin/sh' \
    'printf "%s\n" "$@" >> "${STUB_BIN_DIR}/code.calls"' \
    'case "$*" in' \
    '    "--list-extensions") printf "%s\n" "publisher.installed-ext" ;;' \
    'esac' \
    > "${STUB_BIN_DIR}/codium"
chmod +x "${STUB_BIN_DIR}/codium"

printf '%s\n' \
    '#!/bin/sh' \
    'printf "%s\n" "$@" >> "${STUB_BIN_DIR}/cargo.calls"' \
    'case "$*" in' \
    '    "install --list") printf "%s\n" "installed-crate v1.0.0:" ;;' \
    'esac' \
    > "${STUB_BIN_DIR}/cargo"
chmod +x "${STUB_BIN_DIR}/cargo"

PATH="${STUB_BIN_DIR}:${PATH}"
export PATH

# Neutralise system-info.sh detection, then source the module.
DISTRO_FAMILY='Arch'
OS='Linux'
export DISTRO_FAMILY OS

. "${REPO_DIR:-.}/scripts/common/filesystem.sh"

# Tests must never escalate privileges (no sudo/su password prompts).
# package-management.sh sources common.sh, which redefines run_as_su;
# stub it again after sourcing.
run_as_su() {
    "${@}"
}

HAS_SU_PRIVILEGES=true
ROOT_ETC="${STUB_BIN_DIR}/etc"
ROOT_USR_BIN="${STUB_BIN_DIR}/usr/bin"
XDG_DATA_HOME="${STUB_BIN_DIR}/xdg-data"
mkdir -p "${ROOT_ETC}" "${ROOT_USR_BIN}" "${XDG_DATA_HOME}/applications" "${XDG_DATA_HOME}/Steam/steamapps"
export ROOT_ETC ROOT_USR_BIN XDG_DATA_HOME

. "${REPO_DIR:-.}/scripts/common/package-management.sh"

run_as_su() {
    "${@}"
}
HAS_SU_PRIVILEGES=false

# --- Tests ----------------------------------------------------------

test_is_native_package_installed_arch() {
    DISTRO_FAMILY='Arch'
    assert_true "installed package is found via pacman -Q" is_native_package_installed installed-pkg
    assert_false "unknown package is not found via pacman -Q" is_native_package_installed missing-pkg
}

test_is_native_package_installed_debian() {
    DISTRO_FAMILY='Debian'
    assert_true "installed package is found via apt-cache policy" is_native_package_installed installed-pkg
    assert_false "package with Installed: (none) is not installed" is_native_package_installed unknown-pkg
    DISTRO_FAMILY='Arch'
}

test_is_native_package_required() {
    DISTRO_FAMILY='Arch'
    assert_true "package required by another is required" is_native_package_required installed-pkg
    assert_false "package required by none is not required" is_native_package_required orphan-pkg
    DISTRO_FAMILY='Debian'
    assert_false "non-Arch distros have no required-by check" is_native_package_required installed-pkg
    DISTRO_FAMILY='Arch'
}

test_is_flatpak_installed() {
    assert_true "installed flatpak app without branch" is_flatpak_installed org.example.App
    assert_true "installed flatpak app with branch" is_flatpak_installed org.example.App/stable
    assert_false "installed flatpak app with wrong branch" is_flatpak_installed org.example.App/beta
    assert_false "unknown flatpak app" is_flatpak_installed org.example.Missing
}

test_is_vscode_extension_installed() {
    assert_true "listed extension is installed" is_vscode_extension_installed publisher.installed-ext
    assert_false "unlisted extension is not installed" is_vscode_extension_installed publisher.missing-ext
}

test_is_cargo_package_installed() {
    assert_true "listed crate is installed" is_cargo_package_installed installed-crate
    assert_false "unlisted crate is not installed" is_cargo_package_installed missing-crate
}

test_is_github_package_installed() {
    local OLD_PACKAGES_DIR="${LINUX_SETUP_SCRIPT_PACKAGES_DIR}"
    LINUX_SETUP_SCRIPT_PACKAGES_DIR="${TEST_TEMP_DIR}/packages"
    mkdir -p "${LINUX_SETUP_SCRIPT_PACKAGES_DIR}/gh-pkg"
    printf 'github\n' > "${LINUX_SETUP_SCRIPT_PACKAGES_DIR}/gh-pkg/medium"
    printf '1.0.0\n' > "${LINUX_SETUP_SCRIPT_PACKAGES_DIR}/gh-pkg/version"
    mkdir -p "${LINUX_SETUP_SCRIPT_PACKAGES_DIR}/local-pkg"
    printf 'local\n' > "${LINUX_SETUP_SCRIPT_PACKAGES_DIR}/local-pkg/medium"
    printf '1.0.0\n' > "${LINUX_SETUP_SCRIPT_PACKAGES_DIR}/local-pkg/version"
    mkdir -p "${LINUX_SETUP_SCRIPT_PACKAGES_DIR}/incomplete-pkg"
    printf 'github\n' > "${LINUX_SETUP_SCRIPT_PACKAGES_DIR}/incomplete-pkg/medium"

    assert_true "github package with metadata is installed" is_github_package_installed gh-pkg
    assert_false "non-github medium is not a github package" is_github_package_installed local-pkg
    assert_false "missing version file is not installed" is_github_package_installed incomplete-pkg
    assert_false "unknown package is not installed" is_github_package_installed missing-pkg

    LINUX_SETUP_SCRIPT_PACKAGES_DIR="${OLD_PACKAGES_DIR}"
}

test_is_steam_app_installed() {
    printf '"appid" "1234"\n' > "${XDG_DATA_HOME}/Steam/steamapps/appmanifest_1234.acf"

    assert_true "appmanifest present means installed" is_steam_app_installed 1234
    assert_false "missing appmanifest means not installed" is_steam_app_installed 9999
}

test_is_webapp_installed() {
    printf '[Desktop Entry]\nName=Example\n' > "${XDG_DATA_HOME}/applications/my-webapp.desktop"

    assert_true "desktop file present means webapp installed" is_webapp_installed my-webapp
    assert_false "missing desktop file means not installed" is_webapp_installed missing-webapp
}

test_is_package_installed_dispatch() {
    OS='Linux'
    DISTRO_FAMILY='Arch'
    assert_true "native package found through dispatcher" is_package_installed installed-pkg

    OS='Android'
    assert_false "non-Android function is not consulted on Android" is_package_installed installed-pkg
    OS='Linux'
}

test_begin
run_test "is_native_package_installed (Arch)" test_is_native_package_installed_arch
run_test "is_native_package_installed (Debian)" test_is_native_package_installed_debian
run_test "is_native_package_required" test_is_native_package_required
run_test "is_flatpak_installed" test_is_flatpak_installed
run_test "is_vscode_extension_installed" test_is_vscode_extension_installed
run_test "is_cargo_package_installed" test_is_cargo_package_installed
run_test "is_github_package_installed" test_is_github_package_installed
run_test "is_steam_app_installed" test_is_steam_app_installed
run_test "is_webapp_installed" test_is_webapp_installed
run_test "is_package_installed dispatch" test_is_package_installed_dispatch
test_end
