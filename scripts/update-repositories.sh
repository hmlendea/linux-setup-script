#!/bin/sh
set -eu
. "scripts/common/filesystem.sh"
. "${REPO_SCRIPTS_COMMON_DIR}/package-management.sh"
. "${REPO_SCRIPTS_COMMON_DIR}/system-info.sh"

printf '%b\n' 'Updating the \e[0;32msystem package repositories\e[0m ...'
if [ "${DISTRO_FAMILY}" = 'Alpine' ]; then
    call_package_manager update
elif [ "${DISTRO_FAMILY}" = 'Arch' ]; then
    call_package_manager -Syy

    printf '%b\n' 'Updating the \e[0;32mpackage signing keys and certificates\e[0m ...'
    run_as_su pacman -S --needed --noconfirm \
        archlinux-keyring \
        ca-certificates \
        ca-certificates-mozilla

    does_bin_exist 'pkgfile' && run_as_su pkgfile -u
elif [ "${DISTRO_FAMILY}" = 'Android' ] \
  || [ "${DISTRO_FAMILY}" = 'Debian' ] \
  || [ "${DISTRO_FAMILY}" = 'Ubuntu' ]; then
    call_package_manager update
fi

if does_bin_exist 'flatpak'; then
    printf '%b\n' 'Updating the \e[0;32msystem flatpak remotes\e[0m ...'
    run_as_su flatpak --system update --appstream
    printf '%b\n' 'Updating the \e[0;32muser flatpak remotes\e[0m ...'
    flatpak update --user --appstream
fi
