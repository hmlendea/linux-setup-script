#!/bin/sh

# ${UID} exists only in bash; dash and busybox sh leave it unset and
# entry scripts run under `set -u`. Resolve the current user ID once,
# portably, for every root check in the sourced libraries.
: "${CURRENT_UID:=$(id -u)}"

run_as_su() {
    if [ "${CURRENT_UID}" -eq 0 ]; then
        "${@}"
    elif ${HAS_SU_PRIVILEGES}; then
        if [ "${DISTRO_FAMILY}" = 'Android' ]; then
            local SU_COMMAND=''
            local SU_ARG=''
            local SU_QUOTED_ARG=''

            for SU_ARG in "${@}"; do
                case ${SU_ARG} in
                    *[!A-Za-z0-9_,.:/@%+\-]*) SU_QUOTED_ARG="'${SU_ARG}'" ;;
                    *) SU_QUOTED_ARG=${SU_ARG} ;;
                esac
                SU_COMMAND="${SU_COMMAND:+${SU_COMMAND} }${SU_QUOTED_ARG}"
            done

            su -c "${SU_COMMAND}"
        else
            sudo "${@}"
        fi
    else
        echo "Failed to run '${*}': Missing SU privileges!" >&2
        return 1
    fi
}

get_preferred_script_shell() {
    if does_bin_exist "bash"; then
        echo "bash"
    elif does_bin_exist "zsh"; then
        echo "zsh"
    else
        echo "sh"
    fi
}

run_script() {
    local SCRIPT_PATH="${1:-}"
    local SHELL_BIN=""

    printf '%b\n' "Executing as \e[1;94m${USER}\e[0;39m: '${SCRIPT_PATH}'..."

    SHELL_BIN="$(get_preferred_script_shell)"
    "${SHELL_BIN}" "${@}"
}

run_script_as_su() {
    ! ${HAS_SU_PRIVILEGES} && return

    local SCRIPT_PATH="${1:-}"
    local SHELL_BIN=""

    printf '%b\n' "Executing as \e[1;91mroot\e[0;39m: '${SCRIPT_PATH}'..."

    SHELL_BIN="$(get_preferred_script_shell)"
    run_as_su "${SHELL_BIN}" "${@}"
}

LANG=en_US.UTF-8 # Fix for commands such as `yes`
