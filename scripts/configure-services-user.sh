#!/bin/bash
set -euo pipefail
source "scripts/common/filesystem.sh"
source "${REPO_SCRIPTS_COMMON_DIR}/common.sh"
source "${REPO_SCRIPTS_COMMON_DIR}/service-management.sh"
source "${REPO_SCRIPTS_COMMON_DIR}/system-info.sh"

[[ "${DISTRO}" =~ 'WSL' ]] && exit

if [ "${OS}" =  'Linux' ]; then
    if [ "${DESKTOP_ENVIRONMENT}" = 'GNOME' ]; then
        if does_bin_exist 'gnome-software'; then
            mask_user_services \
                'gnome-software' \
                'gnome-software-monitor'
        fi

        mask_user_services \
            'ibus' \
            'org.gnome.SettingsDaemon.Sharing' \
            'org.gnome.SettingsDaemon.Smartcard' \
            'org.gnome.SettingsDaemon.UsbProtection' \
            'org.gnome.SettingsDaemon.Wacom'

        if ! ${POWERFUL_PC}; then
            mask_user_services \
                'tracker-miner-fs' \
                'tracker-extract' \
                'tracker-store'
        fi
    fi

    does_bin_exist 'localsearch' && mask_user_service 'localsearch-3'
    does_bin_exist 'obexctl' && mask_user_service 'obex'
    does_bin_exist 'pipewire' && disable_user_service 'filter-chain'

    # Enable ssh-agent socket for SSH key management
    if does_bin_exist 'ssh-agent'; then
        if does_file_exist "${ROOT_USR_LIB}/systemd/user/ssh-agent.socket"; then
            enable_user_service 'ssh-agent.socket'
        elif does_file_exist "${ROOT_USR_LIB}/systemd/user/gcr-ssh-agent.socket"; then
            enable_user_service 'gcr-ssh-agent.socket'
        fi
    fi
fi
