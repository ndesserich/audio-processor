FILESEXTRAPATHS:prepend := "${THISDIR}/files:"

SRC_URI:append:linux = " file://system-user.dtsi"

do_configure:append:linux() {
    USER_DTSI="${UNPACKDIR}/system-user.dtsi"
    [ -f "$USER_DTSI" ] || USER_DTSI="${WORKDIR}/system-user.dtsi"
    TARGET_DTS="${S}/cortexa53-linux.dts"
    [ -f "$TARGET_DTS" ] || TARGET_DTS="${WORKDIR}/cortexa53-linux.dts"
    if [ -f "$TARGET_DTS" ] && [ -f "$USER_DTSI" ]; then
        cp "$USER_DTSI" "$(dirname "$TARGET_DTS")/aup-zu3-user.dtsi"
        if ! grep -q 'aup-zu3-user.dtsi' "$TARGET_DTS"; then
            printf '\n/include/ "aup-zu3-user.dtsi"\n' >> "$TARGET_DTS"
        fi
    fi
}
