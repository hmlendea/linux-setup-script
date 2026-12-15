#!/bin/bash
set -euo pipefail
source "scripts/common/filesystem.sh"
source "${REPO_SCRIPTS_COMMON_DIR}/common.sh"
source "${REPO_SCRIPTS_COMMON_DIR}/package-management.sh"
source "${REPO_SCRIPTS_COMMON_DIR}/system-info.sh"

function announce_packages_update {
    local PACKAGES_CATEGORY="${1}"

    echo ''
    echo -e "Updating the \e[0;32m${PACKAGES_CATEGORY} packages\e[0m ..."
}

function update_system_packages() {
    if [ "${DISTRO_FAMILY}" = 'Alpine' ] \
    || [ "${DISTRO_FAMILY}" = 'Android' ] \
    || [ "${DISTRO_FAMILY}" = 'Debian' ] \
    || [ "${DISTRO_FAMILY}" = 'Ubuntu' ]; then
        call_package_manager upgrade
    elif [ "${DISTRO_FAMILY}" = 'Arch' ]; then
        call_package_manager -Su
    fi
}

function filter_gnome_extension_update_output() {
    grep -v 'The extension is up-to-date' | \
      grep -v 'Searching extensions.gnome.org' | \
      grep -v 'Extension not available for GNOME Shell [0-9]' | \
      grep -v 'This extension is available for the following' | \
      grep -v '^\s*-\s*[0-9]' | \
      grep -v 'Type a version to install' | \
      grep -v '^\s*$'
}

if ! is_distro_immutable; then
    echo -e 'Updating the \e[0;32msystem packages\e[0m ...'

    announce_packages_update 'system'
    update_system_packages
fi

if does_bin_exist 'cargo-update'; then
    call_cargo install --list | \
        grep '^[^ ]' | \
        cut -d' ' -f1 | \
        sed 's/:$//' | \
        while read -r PACKAGE; do
            echo "Updating ${PACKAGE}..."
            call_cargo install --force "${PACKAGE}"
        done
fi

if does_bin_exist 'flatpak'; then
    announce_packages_update 'flatpak'
    call_flatpak update
fi

if does_bin_exist 'gnome-shell-extension-installer'; then
    announce_packages_update 'GNOME extension'

    gnome-shell-extension-installer --yes --update --restart-shell | filter_gnome_extension_update_output
fi

if [ "${DISTRO_FAMILY}" = 'Ubuntu' ]; then
    does_bin_exist 'pihole' && run_as_su pihole -up
fi
