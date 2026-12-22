#!/bin/sh
. "scripts/common/filesystem.sh"
. "${REPO_DIR}/scripts/common/common.sh"

is_value_string() {
    local VALUE="${*}"

    if printf '%s\n' "${VALUE}" | grep -qE '^\[[0-9]+(\.[0-9]+)*(,[[:space:]]*[0-9]+(\.[0-9]+)*)*\]$'; then return 1; fi # False


    if ! printf '%s\n' "${VALUE}" | grep -qE '^[0-9][0-9.]*$' \
    && ! printf '%s\n' "${VALUE}" | grep -qE '^uint[0-9]+ [0-9]+$'; then
        if [ "${VALUE}" != "true" ] && [ "${VALUE}" != "false" ]; then
            return 0 # True
        fi
    fi

    return 1 # False
}

get_config_value() {
    local SEPARATOR="="

    if [ "${1}" = "--separator" ]; then
        shift
        SEPARATOR="${1}"
        shift
    fi

    local FILE_CONTENT=""
    local FILE_PATH="${1}"
    local KEY="${2}"

    [ ! -f "${FILE_PATH}" ] && return

    FILE_CONTENT=$(read_file "${FILE_PATH}")

    printf '%s\n' "${FILE_CONTENT}" | grep "^${KEY}[[:space:]]*${SEPARATOR}" | sed \
        -e 's/^[^'"${SEPARATOR}"']*'"${SEPARATOR}"'//g' \
        -e 's/^[[:space:]]*//g' -e 's/[[:space:]]*$//g'
}

set_config_value() {
    local SEPARATOR='='
    local QUOTE="'"
    local SECTION=''

    [ "${1}" = '--separator' ] && shift && SEPARATOR="${1}" && shift
    [ "${1}" = '--quote' ] && shift && QUOTE="${1}" && shift
    [ "${1}" = '--section' ] && shift && SECTION="${1}" && shift

    local FILE="${1}"
    local KEY="${2}"
    local VALUE=""; [ $# -gt 2 ] && shift 2 && VALUE="$*"

    [ ! -f "${FILE}" ] && return

    case ${FILE} in
    *.json)
        set_json_property "${FILE}" "${KEY}" "${VALUE}"
        ;;
    *.xml)
        set_xml_node "${FILE}" "${KEY}" "${VALUE}"
        ;;
    *)
        if [ -n "${SECTION}" ]; then
            set_ini_config_value \
                --separator "${SEPARATOR}" --quote "${QUOTE}" --section "${SECTION}" \
                "${FILE}" "${KEY}" "${VALUE}"
        else
            set_ini_config_value \
                --separator "${SEPARATOR}" --quote "${QUOTE}" \
                "${FILE}" "${KEY}" "${VALUE}"
        fi
        ;;
    esac
}

set_ini_config_value() {
    local SEPARATOR='='
    local QUOTE="'"
    local SECTION=''
    local SECTIONS_COUNT=0

    [ "${1}" = '--separator' ] && shift && SEPARATOR="${1}" && shift
    [ "${1}" = '--quote' ] && shift && QUOTE="${1}" && shift
    [ "${1}" = '--section' ] && shift && SECTION="${1}" && shift

    [ "${SEPARATOR}" = ':' ] && SEPARATOR=': '

    local FILE_PATH="${1}"
    local KEY="${2}"
    local VALUE_RAW=""; [ $# -gt 2 ] && shift 2 && VALUE_RAW="$*"

    if [ -z "${FILE_PATH}" ]; then
        echo "ERROR: File path cannot be empty!"
        return
    fi

    create_file "${FILE_PATH}"

    local VALUE="${VALUE_RAW}"
    local FILE_CONTENT=""

    if printf '%s\n' "${VALUE_RAW}" | grep -qE '[[:space:]!()]'; then VALUE="${QUOTE}${VALUE}${QUOTE}"; fi

    FILE_CONTENT=$(read_file "${FILE_PATH}")

    CURRENT_VALUE=$(get_config_value --separator "${SEPARATOR}" "${FILE_PATH}" "${KEY}" || true)

    if [ "${CURRENT_VALUE}" = "${VALUE}" ]; then
        return
    elif is_value_string "${VALUE}"; then
        if [ "'${CURRENT_VALUE}'" = "${VALUE}" ] \
        || [ "\"${CURRENT_VALUE}\"" = "${VALUE}" ]; then
            return
        fi
    fi

    SECTIONS_COUNT=$(printf '%s\n' "${FILE_CONTENT}" | grep -c "^\\[" || true)

    if printf '%s\n' "${FILE_CONTENT}" | grep -q "^${KEY}\s*${SEPARATOR}.*$"; then
        if [ -w "${FILE_PATH}" ]; then
            sed -i 's|^'"${KEY}\s*${SEPARATOR}"'.*$|'"${KEY}${SEPARATOR}${VALUE}"'|g' "${FILE_PATH}"
        else
            sudo sed -i 's|^'"${KEY}\s*${SEPARATOR}"'.*$|'"${KEY}${SEPARATOR}${VALUE}"'|g' "${FILE_PATH}"
        fi

    else
        if [ -n "${SECTION}" ] && printf '%s\n' "${FILE_CONTENT}" | grep -q "^\[${SECTION}\]$"; then
            if printf '%s\n' "${FILE_CONTENT}" | grep -q "^\s*#\s*${KEY}\s*${SEPARATOR}"; then
                if [ -w "${FILE_PATH}" ]; then
                    sed -i 's|^\s*#\s*'"${KEY}"'\s*'"${SEPARATOR}"'.*|'"${KEY}${SEPARATOR}${VALUE}"'|g' "${FILE_PATH}"
                else
                    sudo sed -i 's|^\s*#\s*'"${KEY}"'\s*'"${SEPARATOR}"'.*|'"${KEY}${SEPARATOR}${VALUE}"'|g' "${FILE_PATH}"
                fi
            else
                local SECTION_FIRST_LINE=$(grep -n "^\[${SECTION}\]$" "${FILE_PATH}" | awk -F: '{print $1}')
                local SECTION_LAST_LINE=$(grep -n "^\[.*\]$" "${FILE_PATH}" | awk -F: -v start="${SECTION_FIRST_LINE}" '$1 > start {print $1; exit}')

                if [ -z "${SECTION_LAST_LINE}" ]; then
                    append_line "${FILE_PATH}" "${KEY}${SEPARATOR}${VALUE}"
                else
                    if [ -w "${FILE_PATH}" ]; then
                        sed -i "${SECTION_LAST_LINE}i ${KEY}${SEPARATOR}${VALUE}" "${FILE_PATH}"
                    else
                        run_as_su sed -i "${SECTION_LAST_LINE}i ${KEY}${SEPARATOR}${VALUE}" "${FILE_PATH}"
                    fi
                fi
            fi
        elif [ -n "${SECTION}" ]; then
            append_line "${FILE_PATH}" "[${SECTION}]"
            append_line "${FILE_PATH}" "${KEY}${SEPARATOR}${VALUE}"
        else
            append_line "${FILE_PATH}" "${KEY}${SEPARATOR}${VALUE}"
        fi
    fi

    echo "${FILE_PATH} >>> ${KEY}${SEPARATOR}${VALUE}"
}

set_config_values() {
    local SEPARATOR="="
    local QUOTE="'"
    local SECTION=""

    if [ "${1}" = "--separator" ]; then
        shift
        SEPARATOR="${1}"
        shift
    fi

    [ "${1}" = '--quote' ] && shift && QUOTE="${1}" && shift

    if [ "${1}" = "--section" ]; then
        shift
        SECTION="${1}"
        shift
    fi

    local FILE="${1}" && shift

    [ ! -f "${FILE}" ] && return

    if [ "$(( $# % 2))" -ne 0 ]; then
        echo "ERROR: Invalid arguments (count: $#) for set_config_values: ${*}" >&2
        exit 1
    fi

    local PAIRS_COUNT=$(($# / 2))

    for I in $(seq 1 ${PAIRS_COUNT}); do
        local KEY="${1}" && shift
        local VAL="${1}" && shift

        if [ -n "${KEY}" ] && [ -n "${VAL}" ]; then
            set_config_value --separator "${SEPARATOR}" --quote "${QUOTE}" --section "${SECTION}" "${FILE}" "${KEY}" "${VAL}"
        fi
    done
}

set_firefox_config() {
    local PROFILE_PATH="${1}"
    local KEY="${2}"
    local VALUE_RAW=""; [ $# -gt 2 ] && shift 2 && VALUE_RAW="$*"
    local PREFS_FILE="${PROFILE_PATH}/prefs.js"
    local INVALID_PREFS_FILE="${PROFILE_PATH}/Invalidprefs.js"

    create_file "${PREFS_FILE}"

    local VALUE=$(echo "${VALUE_RAW}" | sed -e 's/^\s*//g' -e 's/\s*$//g')

    is_value_string "${VALUE}" && VALUE="\"${VALUE}\""

    local PREFS_FILE_CONTENT=$(cat "${PREFS_FILE}")
    local INVALID_PREFS_FILE_CONTENT=""
    [ -f "${INVALID_PREFS_FILE}" ] && INVALID_PREFS_FILE_CONTENT=$(cat "${INVALID_PREFS_FILE}")

    VALUE=$(echo "${VALUE}" | sed -e 's/[]\/$*.^|[]/\\&/g')

    # If the key is invalid
#    if [ $(printf '%s\n' "${INVALID_PREFS_FILE_CONTENT}" | grep -c "\"${KEY}\"") -gt 0 ]; then
#        return
#    fi

    # If the value is not already set
    if [ $(printf '%s\n' "${PREFS_FILE_CONTENT}" | grep -c "^user_pref(\"${KEY}\", *${VALUE});$") = 0 ] && \
       [ $(printf '%s\n' "${PREFS_FILE_CONTENT}" | grep -c "^user_pref(\"${KEY}\", *\"${VALUE}\");$") = 0 ] && \
       [ $(printf '%s\n' "${INVALID_PREFS_FILE_CONTENT}" | grep -c "\"${KEY}\"") = 0 ]; then
        # If the config key already exists (with a different value)
        if [ $(printf '%s\n' "${PREFS_FILE_CONTENT}" | grep -c "^user_pref(\"${KEY}.*$") -gt 0 ]; then
            sed -i '/^user_pref('"\"${KEY}"'/d' "${PREFS_FILE}"
        fi

        append_line "${PREFS_FILE}" "user_pref(\"${KEY}\", ${VALUE});"

        echo "${PREFS_FILE} >>> ${KEY} = ${VALUE_RAW}"
    fi
}

set_json_property() {
    local FILE_PATH="${1}"

    [ ! -f "${FILE_PATH}" ] && return
    if ! does_bin_exist "jq"; then
    	echo "Cannot configure '${FILE_PATH}': 'jq' is not installed"
    	return
    fi

    local PROPERTY="${2}"
    local VALUE_RAW=""; [ $# -gt 2 ] && shift 2 && VALUE_RAW="$*"

    case ${PROPERTY} in
    .*) ;;
    *) PROPERTY=".[$(printf '%s' "${PROPERTY}" | jq -Rsa .)]" ;;
    esac

    local FILE_CONTENT=$(cat "${FILE_PATH}" | grep -v "^[ \t]*//" | tr -d '\n' | sed 's/,[ \t]*}/ }/g')
    local CURRENT_VALUE=$(printf '%s\n' "${FILE_CONTENT}" | jq "${PROPERTY}")

    if is_value_string "${VALUE_RAW}"; then
        if [ "\"${VALUE_RAW}\"" != "${CURRENT_VALUE}" ]; then
            local UPDATED_CONTENT
            UPDATED_CONTENT=$(printf '%s\n' "${FILE_CONTENT}" | jq --arg value "${VALUE_RAW}" "${PROPERTY}=\$value") || return 1

            if [ -w "${FILE_PATH}" ]; then
                printf '%s\n' "${UPDATED_CONTENT}" > "${FILE_PATH}"
            elif ${HAS_SU_PRIVILEGES}; then
                printf '%s\n' "${UPDATED_CONTENT}" | run_as_su tee "${FILE_PATH}" > /dev/null
            else
                echo "Cannot set ${PROPERTY}=${VALUE_RAW} in ${FILE_PATH}"
                return
            fi

            echo "${FILE_PATH} >>> ${PROPERTY}=\"${VALUE_RAW}\""
        fi

        return
    fi

    local VALUE="${VALUE_RAW}"
    VALUE=$(echo "${VALUE}" | sed -e 's/[]\/\$*.^|[]/\\&/g')
    VALUE=$(echo "${VALUE}" | sed 's/\\\././g') # dirty fix

    # If the value is not already set
    if [ "${VALUE}" != "${CURRENT_VALUE}" ] \
    && [ "${VALUE_RAW}" != "${CURRENT_VALUE}" ] \
    && [ "\"${VALUE_RAW}\"" != "${CURRENT_VALUE}" ]; then
        local UPDATED_CONTENT
        UPDATED_CONTENT=$(printf '%s\n' "${FILE_CONTENT}" | jq "${PROPERTY}"'='"${VALUE}") || return 1

        if [ -w "${FILE_PATH}" ]; then
            printf '%s\n' "${UPDATED_CONTENT}" > "${FILE_PATH}"
        elif ${HAS_SU_PRIVILEGES}; then
            printf '%s\n' "${UPDATED_CONTENT}" | run_as_su tee "${FILE_PATH}" > /dev/null
        else
            echo "Cannot set ${PROPERTY}=${VALUE} in ${FILE_PATH}"
            return
        fi

        echo "${FILE_PATH} >>> ${PROPERTY}=${VALUE}"
    fi
}

set_xml_node() {
    FILE="${1}"
    NODE_RAW="${2}"
    VALUE_RAW=""; [ $# -gt 2 ] && shift 2 && VALUE_RAW="$*"

    [ ! -f "${FILE}" ] && return
    if ! does_bin_exist 'xmlstarlet'; then
    	echo "Cannot configure '${FILE}': 'xmlstarlet' is not installed"
    	return
    fi

    NAMESPACE=$(cat "${FILE}" | grep "xmlns=" | sed 's/.*xmlns=\"\([^\"]*\)\".*/\1/g')
    VALUE=$(echo "${VALUE_RAW}" | sed -e 's/[]\/$*.^|[]/\\&/g')

    if [ -z "${NAMESPACE}" ]; then
        NODE=${NODE_RAW}
    else
        NODE=$(echo "${NODE_RAW}" | sed 's/\/\([^\/]\)/\/x:\1/g')
    fi

    OLD_VALUE=$(xmlstarlet sel -N x="${NAMESPACE}" -t -v ''"${NODE}"'' -n "${FILE}")

    if [ "${VALUE}" != "${OLD_VALUE}" ]; then
        echo "${FILE} >>> ${NODE_RAW} = ${VALUE}"
        xmlstarlet ed -L -N x="${NAMESPACE}" -u ''"${NODE}"'' -v ''"${VALUE}"'' "${FILE}"
    fi
}

set_modprobe_option() {
    local FILE="${ROOT_ETC}/modprobe.d/hori-system-config.conf"
    local ACTION="options"
    local MODULE="${1}"
    local KEY="${2}"
    local VALUE="${3-}"

    local FILE_CONTENT=$(cat "${FILE}")

    if [ "${MODULE}" = "blacklist" ]; then
        ACTION="blacklist"
        MODULE="${KEY}"
        KEY=""
        VALUE=""
    fi

    # If the option is not already set
    if [ -n "${KEY}" ]; then
        if [ $(printf '%s\n' "${FILE_CONTENT}" | grep -c "^${ACTION} ${MODULE} ${KEY}=${VALUE}$") = 0 ]; then
            # If the option key already exists (with a different value)
            if [ $(printf '%s\n' "${FILE_CONTENT}" | grep -c "^${ACTION} ${MODULE} ${KEY}=.*$") -gt 0 ]; then
                SED_COMMAND='s|^'"${ACTION} ${MODULE} ${KEY}"'=.*$|'"${ACTION} ${MODULE} ${KEY}"'='"${VALUE}"'|g'
                if [ -w "${FILE}" ]; then
                    sed -i "${SED_COMMAND}" "${FILE}"
                else
                    run_as_su sed -i "${SED_COMMAND}" "${FILE}"
                fi
            else
                append_line "${FILE}" "${ACTION} ${MODULE} ${KEY}=${VALUE}"
            fi

            echo "${FILE} >>> ${ACTION} ${MODULE} ${KEY}=${VALUE}"
        fi
    else
        if ! printf '%s\n' "${FILE_CONTENT}" | grep -q "^${ACTION} ${MODULE}$"; then
            append_line "${FILE}" "${ACTION} ${MODULE}"
            echo "${FILE} >>> ${ACTION} ${MODULE}"
        fi
    fi
}

set_pulseaudio_module_option() {
    FILE="${ROOT_ETC}/pulse/default.pa"
    ACTION="load-module"
    MODULE="${1}"
    KEY="${2}"
    VALUE="${3}"

    FILE_CONTENT=$(cat "${FILE}")

    # If the option is not already set
    if [ -n "${KEY}" ]; then
        if [ $(printf '%s\n' "${FILE_CONTENT}" | grep -c "^${ACTION} ${MODULE} ${KEY}=${VALUE}$") = 0 ]; then
            # If the option key already exists (with a different value)
            if [ $(printf '%s\n' "${FILE_CONTENT}" | grep -c "^${ACTION} ${MODULE} ${KEY}=.*$") -gt 0 ]; then
                run_as_su sed -i 's|^'"${ACTION} ${MODULE} ${KEY}"'=.*$|'"${ACTION} ${MODULE} ${KEY}"'='"${VALUE}"'|g' "${FILE}"
            elif [ $(printf '%s\n' "${FILE_CONTENT}" | grep -c "^${ACTION} ${MODULE}$") -gt 0 ]; then
                run_as_su sed -i 's|^'"${ACTION} ${MODULE}"'$|'"${ACTION} ${MODULE} ${KEY}"'='"${VALUE}"'|g' "${FILE}"
            else
                append_line "${FILE}" "${ACTION} ${MODULE} ${KEY}=${VALUE}"
            fi

            echo "${FILE} >>> ${ACTION} ${MODULE} ${KEY}=${VALUE}"
        fi
    else
        if ! printf '%s\n' "${FILE_CONTENT}" | grep -q "^${ACTION} ${MODULE}$"; then
            append_line "${FILE}" "${ACTION} ${MODULE}"
            echo "${FILE} >>> ${ACTION} ${MODULE}"
        fi
    fi
}

has_gsettings_session() {
    [ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ] || return 1
    [ -d "${XDG_RUNTIME_DIR:-}" ] || return 1

    case ${DBUS_SESSION_BUS_ADDRESS:-} in
    autolaunch:*)
        return 1
        ;;
    esac

    return 0
}

call_gsettings() {
    (! has_gsettings_session) && return

    if [ -z "${SSH_CLIENT:-}" ] && [ -z "${SSH_TTY:-}" ]; then
        gsettings "${@}"
    else
        DISPLAY=:0 gsettings "${@}"
    fi
}

get_gsetting() {
    (! ${HAS_GUI}) && return
    [ "${CURRENT_UID}" -eq 0 ] && return
    (! has_gsettings_session) && return
    (! $(does_bin_exist "gsettings")) && return

    local SCHEMA="${1}"
    local PROPERTY="${2}"

    call_gsettings get "${SCHEMA}" "${PROPERTY}" | sed "s/^'\(.*\)'$/\1/g"
}

set_gsettings() {
    local SCHEMA="${1}" && shift

    if [ "$(( $# % 2))" -ne 0 ]; then
        echo "ERROR: Invalid arguments (count: $#) for set_gsettings: ${*}" >&2
        exit 1
    fi

    local PAIRS_COUNT=$(($# / 2))

    for I in $(seq 1 ${PAIRS_COUNT}); do
        local PROPERTY="${1}" && shift
        local VALUE="${1}" && shift

        if [ -n "${PROPERTY}" ]; then
            set_gsetting "${SCHEMA}" "${PROPERTY}" "${VALUE}"
        fi
    done
}

set_gsetting() {
    (! ${HAS_GUI}) && return
    [ "${CURRENT_UID}" -eq 0 ] && return
    (! has_gsettings_session) && return
    (! does_bin_exist "gsettings") && return

    local SCHEMA="${1}"
    local PROPERTY="${2}"
    local VALUE=""; [ $# -gt 2 ] && shift 2 && VALUE="$*"
    local CURRENT_VALUE=""

    if [ -d "${HOME_VAR_APP}/${SCHEMA}" ]; then
        set_gsetting_flatpak "${SCHEMA}" "${PROPERTY}" "${VALUE}"
        return
    else
        local SCHEMA_ROOT=$(echo "${SCHEMA}" | awk -F"." '{print $1"."$2"."$3}')

        if [ -d "${HOME_VAR_APP}/${SCHEMA_ROOT}" ]; then
            set_gsetting_flatpak "${SCHEMA_ROOT}" "${PROPERTY}" "${VALUE}"
            return
        fi

        local APP_NAME=$(ls "${HOME_VAR_APP}" | grep -i "^${SCHEMA_ROOT}$" | head -n 1)

        if [ -n "${APP_NAME}" ] \
        && [ -d "${HOME_VAR_APP}/${APP_NAME}" ]; then
            set_gsetting_flatpak "${APP_NAME}" "${PROPERTY}" "${VALUE}"
            return
        fi
    fi

    if ! call_gsettings list-schemas | grep -qx "${SCHEMA}"; then
        return
    fi

    if ! call_gsettings writable "${SCHEMA}" "${PROPERTY}" 2>/dev/null | grep -qx "true"; then
        return
    fi

    CURRENT_VALUE=$(get_gsetting "${SCHEMA}" "${PROPERTY}")

    if [ "${CURRENT_VALUE}" != "${VALUE}" ] && \
       [ "${CURRENT_VALUE}" != "'${VALUE}'" ]; then
        echo "GSettings >>> ${SCHEMA}.${PROPERTY}=${VALUE}"
        call_gsettings set "${SCHEMA}" "${PROPERTY}" "${VALUE}"
    fi
}

set_gsetting_flatpak() {
    (! ${HAS_GUI}) && return

    local APP="${1}"
    local PROPERTY="${2}"
    local VALUE="${3}"

    is_value_string "${VALUE}" && VALUE="'${VALUE}'"

    local KEYFILE_PATH="${HOME_VAR_APP}/${APP}/config/glib-2.0/settings/keyfile"

    set_config_value "${KEYFILE_PATH}" "${PROPERTY}" "${VALUE}"
}

get_launcher_entry_section_bounds() {
    local FILE="${1}"
    local SECTION="${2}"

    awk -v section="${SECTION}" '
        $0 == "[" section "]" {
            if (!section_found) {
                section_found = 1
                first_line = NR
            }

            next
        }

        section_found && /^\[.*\]$/ {
            print first_line, NR - 1
            found_end = 1
            exit
        }

        END {
            if (section_found && !found_end) {
                print first_line, NR
            }
        }
    ' "${FILE}"
}

set_launcher_entries() {
    local FILE="${1}" && shift

    if [ ! -f "${FILE}" ]; then
        return
    fi

    if [ "$(( $# % 2))" -ne 0 ]; then
        echo "ERROR: Invalid arguments (count: $#) for set_launcher_entries: ${*}" >&2
        exit 1
    fi

    while [ $# -gt 0 ]; do
        local KEY="${1}" && shift
        local VAL="${1}" && shift

        if [ -n "${KEY}" ]; then
            set_launcher_entry "${FILE}" "${KEY}" "${VAL}"
        fi
    done
}

set_launcher_entry() {
    local FILE="${1}"
    local KEY="${2}"
    local VAL="${3}"
    local SECTION="Desktop Entry"

    if [ ! -f "${FILE}" ]; then
        return
    fi

    case ${KEY} in
    */*)
        SECTION=$(printf '%s\n' "${KEY}" | awk -F'/' '{print $1}')
        KEY=$(printf '%s\n' "${KEY}" | awk -F'/' '{print $2}')
        ;;
    esac

    local FILE_PATH_RAW="$(get_symlink_target "${FILE}")"

    if [ "$#" != "3" ]; then
        echo "ERROR: Invalid arguments (count: $#) for set_launcher_entry: ${*}" >&2
    fi

    if [ ! -x "${FILE}" ]; then
        run_as_su chmod +x "${FILE}"
    fi

    local KEY_ID=$(echo "${KEY}" | sed -e 's/^\([^\[]*\).*/\1/g' -e 's/\s//g')
    local KEY_LANGUAGE=$(echo "${KEY}" | sed -e 's/^'"${KEY_ID}"'//g' -e 's/\s//g' -e 's/^.\(.*\).$/\1/g')

    case $KEY in
    *Categories*)
        VAL="${VAL%;};"
        VAL=$(echo "${VAL}" | sed 's/;;*/;/g')
        ;;
    esac

    if [ "${KEY_ID}" != "FullName" ]; then
        local KEY_ESC="${KEY}"
        local VAL_ESC="${VAL}"
        local VAL_ESC_GREP="${VAL_ESC}"

        local SECTION_FIRST_LINE=1
        local SECTION_LAST_LINE=1

        KEY_ESC=$(echo "${KEY}" | sed -e 's/[]\/$*.^|[]/\\&/g')
        VAL_ESC=$(echo "${VAL}" | sed -e 's/[]\/$*.^|[]/\\&/g')
        VAL_ESC_GREP=$(echo "${VAL_ESC}" | sed 's/\\\//\//g')

        if ! grep -q "^\[${SECTION}\]$" "${FILE}"; then
            append_line "${FILE}" ''
            append_line "${FILE}" "[${SECTION}]"
            append_line "${FILE}" ''
        fi

        SECTION_BOUNDS="$(get_launcher_entry_section_bounds "${FILE}" "${SECTION}")"
        SECTION_FIRST_LINE=$(printf '%s\n' "${SECTION_BOUNDS}" | awk '{print $1}')
        SECTION_LAST_LINE=$(printf '%s\n' "${SECTION_BOUNDS}" | awk '{print $2}')

        if [ -z "${SECTION_FIRST_LINE}" ] || [ -z "${SECTION_LAST_LINE}" ]; then
            SECTION_FIRST_LINE=1
            SECTION_LAST_LINE=$(wc -l "${FILE}" | awk '{print $1}')
        fi

        local SECTION_CONTENTS
        SECTION_CONTENTS=$(sed -n "${SECTION_FIRST_LINE},${SECTION_LAST_LINE}p" "${FILE}")

        if ! printf '%s\n' "${SECTION_CONTENTS}" | grep -q "^${KEY_ESC}=\(${VAL}\|${VAL_ESC_GREP}\)$" \
        || printf '%s\n' "${SECTION_CONTENTS}" | grep -q "^${KEY_ESC}=$"; then
            # If it needs to be updated
            if printf '%s\n' "${SECTION_CONTENTS}" | grep -q "^${KEY_ESC}="; then
                # If it needs to be removed
                if [ -z "${VAL}" ]; then
                    run_as_su sed -i ''"${SECTION_FIRST_LINE}"','"${SECTION_LAST_LINE}"' {/^'"${KEY_ESC}"'=.*$/d}' "${FILE_PATH_RAW}"
                # If it needs to be updated
                else
                    run_as_su sed -i ''"${SECTION_FIRST_LINE}"','"${SECTION_LAST_LINE}"' s|^'"${KEY_ESC}"'=.*$|'"${KEY_ESC}"'='"${VAL}"'|g' "${FILE_PATH_RAW}"
                fi
            # If it needs to be inserted from scratch
            elif [ -n "${VAL}" ]; then
                #if ${HAS_MULTIPLE_SECTIONS}; then
                    run_as_su sed -i "${SECTION_LAST_LINE} i ${KEY_ESC}=${VAL_ESC}" "${FILE_PATH_RAW}"
                #else
                #    append_line "${FILE}" "${KEY}=${VAL}"
                #fi
            fi

            local KEY_TO_PRINT
            KEY_TO_PRINT=$(echo "${SECTION}/${KEY}" | sed 's/Desktop Entry\///g')

            echo "${FILE} >>> ${KEY_TO_PRINT}=${VAL}"
        fi
    fi


    if [ "${KEY_ID}" = "Name" ]; then
        set_launcher_entry_for_language "${FILE}" "${KEY_LANGUAGE}" "${SECTION}/Name" "${VAL}"
        #if [ "${KEY_LANGUAGE}" = en* ]; then
        #    set_launcher_entry "${FILE}" "${SECTION}/GenericName" "${VAL}"
        #else
        #    set_launcher_entry_for_language "${FILE}" "${KEY_LANGUAGE}" "${SECTION}/GenericName" "${VAL}"
        #fi
    elif [ "${KEY_ID}" = "FullName" ]; then
        set_launcher_entry_for_language "${FILE}" "${KEY_LANGUAGE}" "${SECTION}/X-GNOME-${KEY_ID}" "${VAL}"
        set_launcher_entry_for_language "${FILE}" "${KEY_LANGUAGE}" "${SECTION}/X-MATE-${KEY_ID}" "${VAL}"
    elif [ "${KEY_ID}" = "Comment" ] \
      || [ "${KEY_ID}" = "GenericName" ] \
      || [ "${KEY_ID}" = "Icon" ] \
      || [ "${KEY_ID}" = "Keywords" ]; then
        set_launcher_entry_for_language "${FILE}" "${KEY_LANGUAGE}" "${SECTION}/${KEY_ID}" "${VAL}"
    fi
}

set_launcher_entry_for_language() {
    local FILE="${1}"
    local LANGUAGE="${2}"
    local KEY="${3}"
    local VALUE="${4}"

    if [ -z "${LANGUAGE}" ] \
    || [ "${LANGUAGE}" = "en" ]; then
        set_launcher_entry_english "${FILE}" "${KEY}" "${VALUE}"
    elif [ "${LANGUAGE}" = "es" ]; then
        set_launcher_entry_spanish "${FILE}" "${KEY}" "${VALUE}"
    elif [ "${LANGUAGE}" = "ro" ]; then
        set_launcher_entry_romanian "${FILE}" "${KEY}" "${VALUE}"
    fi
}

set_launcher_entry_for_locales() {
    local FILE="${1}"
    local KEY="${2}"
    local VALUE="${3}"
    shift 3

    local LOCALE

    for LOCALE in "${@}"; do
        set_launcher_entry "${FILE}" "${KEY}[${LOCALE}]" "${VALUE}"
    done
}

set_launcher_entry_english() {
    local FILE="${1}"
    local KEY="${2}"

    shift 2
    local VAL="${*}"

    set_launcher_entry_for_locales "${FILE}" "${KEY}" "${VAL}" \
        en_AU en_CA en_GB en_NZ en_US en_ZA
}

set_launcher_entry_romanian() {
    local FILE="${1}"
    local KEY="${2}"

    shift 2
    local VAL="${*}"

    set_launcher_entry_for_locales "${FILE}" "${KEY}" "${VAL}" \
        ro_RO ro_MD
}
set_launcher_entry_spanish() {
    local FILE="${1}"
    local KEY="${2}"

    shift 2
    local VAL="${*}"

    set_launcher_entry_for_locales "${FILE}" "${KEY}" "${VAL}" \
        es_AR es_CL es_ES es_MX
}

create_launcher() {
    local FILE_PATH="${1}"
    local FILE_NAME="${FILE_PATH##*/}"
    local FILE_LABEL="${FILE_NAME%.*}"
    local NAME=$(echo "${FILE_LABEL}" | sed -e 's/-/ /g' -e 's/^./\U&/g' -e 's/\s./\U&/g')

    if [ ! -f "${FILE_PATH}" ]; then
        create_file "${FILE_PATH}"
        {
            echo "[Desktop Entry]"
            echo "Version=1.0"
            echo "NoDisplay=false"
            echo "Encoding=UTF-8"
            echo "Type=Application"
            echo "Terminal=false"
            echo "Exec=${NAME}"
            echo "StartupWMClass=${NAME}"
            echo "Name=${NAME}"
            echo "Comment=${NAME}"
            echo "Keywords=${NAME}"
            echo "Icon=${NAME}"
        } > "${FILE_PATH}"

        run_as_su chmod +x "${FILE_PATH}"
    fi
}

get_directory_icon() {
    local DIRECTORY_PATH="${1}"

    ! does_directory_exist "${DIRECTORY_PATH}" && return

    gio info -a 'metadata::custom-icon-name' "${DIRECTORY_PATH}" | awk -F': ' '/custom-icon-name/ {print $2}'
}

set_directory_icon() {
    local DIRECTORY_PATH="${1}"
    local ICON_NAME="${2}"

    ! does_directory_exist "${DIRECTORY_PATH}" && return

    local CURRENT_ICON
    CURRENT_ICON="$(get_directory_icon "${DIRECTORY_PATH}")"

    if [ "${CURRENT_ICON}" != "${ICON_NAME}" ]; then
        printf '%b
' "Setting the icon of \e[0;33m${DIRECTORY_PATH}\e[0m to \e[0;33m${ICON_NAME}\e[0m..."
        gio set "${DIRECTORY_PATH}" metadata::custom-icon-name "${ICON_NAME}"
    fi
}
