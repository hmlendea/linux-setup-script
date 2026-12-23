#!/bin/sh
set -eu
. "scripts/common/filesystem.sh"
. "${REPO_DIR}/scripts/common/common.sh"
. "${REPO_DIR}/scripts/common/system-info.sh"

PACMAN_CONF_FILE_PATH="${ROOT_ETC}/pacman.conf"
DATABASES_NEED_UPDATING=false

add_arch_repository() {
    local NAME="${1}"
    local SERVER="${2}"
    local INCLUDE="${3}"
    local SIGLEVEL="${4}"
    local KEY="${5}"

    [ ! -f "${PACMAN_CONF_FILE_PATH}" ] && return

    if ! grep -q "^\[${NAME}\]" "${PACMAN_CONF_FILE_PATH}"; then
        echo "Adding the \"${NAME}\" repository to \"${PACMAN_CONF_FILE_PATH}\"..." >&2

        DATABASES_NEED_UPDATING=true

        append_line "${PACMAN_CONF_FILE_PATH}" ""
        append_line "${PACMAN_CONF_FILE_PATH}" "[${NAME}]"

        [ -n "${SERVER}" ]   && append_line "${PACMAN_CONF_FILE_PATH}" "Server = ${SERVER}"
        [ -n "${INCLUDE}" ]  && append_line "${PACMAN_CONF_FILE_PATH}" "Include = ${INCLUDE}"
        [ -n "${SIGLEVEL}" ] && append_line "${PACMAN_CONF_FILE_PATH}" "SigLevel = ${SIGLEVEL}"

        if [ -n "${KEY}" ]; then
            pacman-key --recv-keys "${KEY}"
            pacman-key --finger "${KEY}"
            pacman-key --lsign "${KEY}"
        fi
    fi
}

add_apt_repository_deb() {
    local REPO_NAME="${1}"
    local REPO_DEB_URL="${2}"

    if dpkg -s "${REPO_NAME}" >/dev/null 2>&1; then
        return 0
    fi

    local TMP_FILE="${LOCAL_INSTALL_TEMP_DIR}/${REPO_NAME}.deb"

    create_directory "${LOCAL_INSTALL_TEMP_DIR}"
    wget -q "${REPO_DEB_URL}" -O "${TMP_FILE}" || return 1

    run_as_su dpkg -i "${TMP_FILE}" || return 1
    remove "${TMP_FILE}"

    run_as_su apt update
}

add_apt_repository_manual() {
    local REPO_NAME="${1}"
    local REPO_LINE="${2}"
    local KEY_URL="${3}"
    local KEYRING_PATH="${4:-}"
    local LIST_FILE="/etc/apt/sources.list.d/${REPO_NAME}.list"

    [ -z "${KEYRING_PATH}" ] \
        && KEYRING_PATH="/usr/share/keyrings/${REPO_NAME}.gpg"

    local DEB_ARCH
    DEB_ARCH="$(dpkg --print-architecture)"

    local DISTRO_CODENAME
    DISTRO_CODENAME="$(. /etc/os-release; echo "${UBUNTU_CODENAME:-${DEBIAN_CODENAME:-${VERSION_CODENAME}}}")"

    REPO_LINE=$(printf '%s' "${REPO_LINE}" | sed 's/\$ARCH/'"${DEB_ARCH}"'/g')
    REPO_LINE=$(printf '%s' "${REPO_LINE}" | sed 's/\$CODENAME/'"${DISTRO_CODENAME}"'/g')
    REPO_LINE=$(printf '%s' "${REPO_LINE}" | sed 's|\$KEYRING|${KEYRING_PATH}|g')

    if [ -f "${LIST_FILE}" ]; then
        return 0
    fi

    if [ -n "${KEY_URL}" ]; then
        wget -qO- "${KEY_URL}" \
            | gpg --dearmor --yes \
            | run_as_su tee "${KEYRING_PATH}" >/dev/null \
            || return 1
    fi

    echo "${REPO_LINE}" \
        | run_as_su tee "${LIST_FILE}" >/dev/null \
        || return 1

    run_as_su apt update
}

add_repository() {
    local REPO_URL="${2}"

    if [ "${DISTRO_FAMILY}" = 'Arch' ]; then
        add_arch_repository "${@}"
    elif [ "${DISTRO_FAMILY}" = 'Debian' ] \
      || [ "${DISTRO_FAMILY}" = 'Ubuntu' ]; then
        case ${REPO_URL} in
    *.deb)
            add_apt_repository_deb "${@}"
            ;;
    *)
            add_apt_repository_manual "${@}"
            ;;
        esac
    fi
}

add_flatpak_remote() {
    local INSTALLATION_METHOD="${1}"
    local REMOTE_NAME="${2}"
    local REMOTE_URL="${3}"

    if ! flatpak remotes --"${INSTALLATION_METHOD}" | grep -q "^${REMOTE_NAME}$"; then
        printf '%b\n' "Adding the \e[0;33m${REMOTE_NAME}\e[0m ${INSTALLATION_METHOD} flatpak remote..."
#       update_file_if_distinct "${REPO_DATA_DIR}/flatpak/keys/${REMOTE_NAME}" "${XDG_DATA_HOME}/flatpak/repo/${REMOTE_NAME}.trustedkeys.gpg"
        flatpak remote-add --"${INSTALLATION_METHOD}" --if-not-exists "${REMOTE_NAME}" "${REMOTE_URL}"
    fi
}

if does_bin_exist 'flatpak'; then
    add_flatpak_remote 'system' 'flathub'      'https://flathub.org/repo/flathub.flatpakrepo'
    add_flatpak_remote 'system' 'flathub-beta' 'https://flathub.org/beta-repo/flathub-beta.flatpakrepo'

    add_flatpak_remote 'user'   'flathub'      'https://flathub.org/repo/flathub.flatpakrepo'
    add_flatpak_remote 'user'   'flathub-beta' 'https://flathub.org/beta-repo/flathub-beta.flatpakrepo'
fi

if [ "${DISTRO_FAMILY}" = 'Arch' ]; then
    add_repository 'hmlendea' 'https://github.com/hmlendea/PKGBUILDs/releases/latest/download/' '' 'Never'

    if [ "${ARCH_FAMILY}" = 'arm' ]; then
        if [ "${ARCH}" = 'aarch64' ]; then
            add_repository 'hmlendea-aarch64' 'https://github.com/hmlendea/PKGBUILDs/releases/latest/download/' '' 'Never'
        fi

#       if [ "${ARCH}" = 'armv7h' ] || [ "${ARCH}" = 'armv7l' ]; then
#           add_repository 'hmlendea-armv7h' 'https://github.com/hmlendea/PKGBUILDs/releases/latest/download/' '' 'Never'
#       fi
    fi

    if [ "${ARCH_FAMILY}" = 'x86' ]; then
        add_repository 'multilib' '' "${ROOT_ETC}/pacman.d/mirrorlist"
        add_repository 'valveaur' "http://repo.steampowered.com/arch/valveaur/" '' '' '8DC2CE3A3D245E64'
        add_repository 'dx37essentials' 'https://dx37.gitlab.io/$repo/$arch' '' 'PackageOptional'

        if [ "${ARCH}" = 'x86_64' ]; then
            add_repository 'hmlendea-x86_64' 'https://github.com/hmlendea/PKGBUILDs/releases/latest/download/' '' 'Never'
        fi
    fi

elif [ "${DISTRO}" = 'Raspberry Pi OS' ]; then
    add_repository \
        'packages-microsoft-prod' \
        "https://packages.microsoft.com/config/debian/${DEBIAN_VERSION}/packages-microsoft-prod.deb"

#   add_repository \
#       'signal-desktop' \
#       'deb [arch=$ARCH signed-by=$KEYRING] https://updates.signal.org/desktop/apt xenial main' \
#       'https://updates.signal.org/desktop/apt/keys.asc'

    add_repository \
        'julians-package-repo' \
        'deb [signed-by=$KEYRING] https://julianfairfax.codeberg.page/package-repo/debs packages main' \
        'https://julianfairfax.codeberg.page/package-repo/pub.gpg'

    add_repository \
        'docker' \
        'deb [arch=$ARCH signed-by=$KEYRING] https://download.docker.com/linux/debian $CODENAME stable' \
        'https://download.docker.com/linux/debian/gpg'

    add_repository \
        'adoptium' \
        'deb https://packages.adoptium.net/artifactory/deb trixie main' \
        'https://packages.adoptium.net/artifactory/api/gpg/key/public' \
        '/etc/apt/trusted.gpg.d/adoptium.gpg'

    if ${IS_GAMING_DEVICE}; then
        add_repository \
            'prismlauncher' \
            'deb [signed-by=$KEYRING] https://prism-launcher-for-debian.github.io/repo $CODENAME main' \
            'https://prism-launcher-for-debian.github.io/repo/prismlauncher.gpg'
    fi

elif [ "${DISTRO_FAMILY}" = 'Ubuntu' ]; then
    add_repository \
        'docker' \
        'deb [arch=$ARCH signed-by=$KEYRING] https://download.docker.com/linux/ubuntu $CODENAME stable' \
        'https://download.docker.com/linux/ubuntu/gpg'
fi
