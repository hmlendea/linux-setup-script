#!/bin/bash
set -euo pipefail
source "scripts/common/filesystem.sh"
source "${REPO_SCRIPTS_COMMON_DIR}/config.sh"
source "${REPO_SCRIPTS_COMMON_DIR}/system-info.sh"

function update_hidden_files_config_if_needed() {
    local CONFIG_FILE_NAME="${1}"
    local DESTINATION_DIR="${2}"

    update_file_if_distinct "${REPO_RC_DIR}/hidden-files/${CONFIG_FILE_NAME}" "${DESTINATION_DIR}/.hidden"
}

if ${HAS_GUI} && [ "${OS}" = 'Linux' ]; then
    if [ "${XDG_DOWNLOAD_DIR}" = "${HOME}/Descărcări" ]; then
        update_hidden_files_config_if_needed 'home-ro' "${HOME}"
        create_symlink "${XDG_DOWNLOAD_DIR}" "${HOME}/Downloads"
    else
        update_hidden_files_config_if_needed 'home' "${HOME}"
    fi
    update_hidden_files_config_if_needed 'home-documents' "${XDG_DOCUMENTS_DIR}"
    update_hidden_files_config_if_needed 'home-downloads' "${XDG_DOWNLOAD_DIR}"

    create_file "${XDG_CONFIG_HOME}/user-dirs.conf"
    echo "$(get_os_language)" > "${XDG_CONFIG_HOME}/user-dirs.locale"

    create_file "${XDG_CONFIG_HOME}/user-dirs.conf"
    set_config_values "${XDG_CONFIG_HOME}/user-dirs.conf" \
        enabled 'True'

    create_file "${XDG_CONFIG_HOME}/user-dirs.dirs"
    set_config_values "${XDG_CONFIG_HOME}/user-dirs.dirs" \
        XDG_DESKTOP_DIR     "\"${XDG_DESKTOP_DIR}\"" \
        XDG_DOCUMENTS_DIR   "\"${XDG_DOCUMENTS_DIR}\"" \
        XDG_DOWNLOAD_DIR    "\"${XDG_DOWNLOAD_DIR=}\"" \
        XDG_MUSIC_DIR       "\"${XDG_MUSIC_DIR}\"" \
        XDG_PICTURES_DIR    "\"${XDG_PICTURES_DIR}\"" \
        XDG_PROJECTS_DIR    "\"${XDG_PROJECTS_DIR}\"" \
        XDG_PUBLICSHARE_DIR "\"${XDG_PUBLICSHARE_DIR}\"" \
        XDG_TEMPLATES_DIR   "\"${XDG_TEMPLATES_DIR}\"" \
        XDG_VIDEOS_DIR      "\"${XDG_VIDEOS_DIR}\""

    set_directory_icon "${XDG_PROJECTS_DIR}" 'folder-projects'

    if does_bin_exist 'org.prismlauncher.PrismLauncher' 'prismlauncher'; then
        MINECRAFT_SCREENSHOTS_DIR="${XDG_PICTURES_DIR}/Screenshots/Minecraft"

        create_directory "${MINECRAFT_SCREENSHOTS_DIR}"

        PRISM_INSTANCES_DIR="${HOME_VAR_APP}/org.prismlauncher.PrismLauncher/data/PrismLauncher/instances"

        for MINECRAFT_INSTANCE in "${HOME_VAR_APP}/org.prismlauncher.PrismLauncher/data/PrismLauncher/instances/"*; do
            [ -d "${MINECRAFT_INSTANCE}" ] || continue

            MINECRAFT_INSTANCE_GAME_DIR="${MINECRAFT_INSTANCE}/.minecraft"
            [ -d "${MINECRAFT_INSTANCE}/minecraft" ] && MINECRAFT_INSTANCE_GAME_DIR="${MINECRAFT_INSTANCE}/minecraft"

            if [ -d "${MINECRAFT_INSTANCE_GAME_DIR}" ]; then
                MINECRAFT_INSTANCE_SCREENSHOTS_DIR="${MINECRAFT_INSTANCE_GAME_DIR}/screenshots"
            
                if [ -d "${MINECRAFT_INSTANCE_SCREENSHOTS_DIR}" ] && \
                   [ ! -L "${MINECRAFT_INSTANCE_SCREENSHOTS_DIR}" ]; then
                    MINECRAFT_INSTANCE_SCREENSHOTS_DIR_FILES=$(ls -A "${MINECRAFT_INSTANCE_SCREENSHOTS_DIR}")
                    if [ "${MINECRAFT_INSTANCE_SCREENSHOTS_DIR_FILES}" ]; then
                        echo "Moving contents of '${MINECRAFT_INSTANCE_SCREENSHOTS_DIR_FILES}' to '${MINECRAFT_SCREENSHOTS_DIR}'..."
                        mv "${MINECRAFT_INSTANCE_SCREENSHOTS_DIR}"/* "${MINECRAFT_SCREENSHOTS_DIR}"
                    fi

                    rm -rf "${MINECRAFT_INSTANCE_SCREENSHOTS_DIR}"
                fi

                create_symlink "${MINECRAFT_SCREENSHOTS_DIR}" "${MINECRAFT_INSTANCE_SCREENSHOTS_DIR}"
            fi
        done
    fi
fi

if [ "${OS}" = 'Android' ]; then
    ANDROID_USER_STORAGE_DIR='/storage/emulated/0'

    create_symlink "${ANDROID_USER_STORAGE_DIR}/Documents" "${XDG_DOCUMENTS_DIR}"
    create_symlink "${ANDROID_USER_STORAGE_DIR}/Download" "${XDG_DOWNLOAD_DIR}"
    create_symlink "${ANDROID_USER_STORAGE_DIR}/Music" "${XDG_MUSIC_DIR}"
    create_symlink "${ANDROID_USER_STORAGE_DIR}/Movies" "${XDG_VIDEOS_DIR}"
    create_symlink "${ANDROID_USER_STORAGE_DIR}/Pictures" "${XDG_PICTURES_DIR}"
    create_symlink "${ANDROID_USER_STORAGE_DIR}/Projects" "${XDG_PROJECTS_DIR}"
    create_symlink "${ANDROID_USER_STORAGE_DIR}/Public" "${XDG_PUBLICSHARE_DIR}"
fi
