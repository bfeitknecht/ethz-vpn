#!/usr/bin/env bash
#
# Connect to the ETHZ VPN on macOS with openconnect.
# This file must work with the bash 3.2 that macOS ships.

set -euo pipefail

VERSION="v0.1.1"
KEY_KURZ="ETHZ_KUERZEL"      # keychain item: ETHZ username (kürzel)
KEY_PASSWD="ETHZ_VPN_PASSWD" # keychain item: ETHZ network password
KEY_TOTP="ETHZ_TOTP_TOKEN"   # keychain item: ETHZ TOTP secret (base32)
REALM="student-net"
SERVER="https://sslvpn.ethz.ch/$REALM"
PID_FILE="/var/run/ethz-vpn.pid"
INTERFACE="utun193" # fixed name, so that `stats` can find it

HELP_MESSAGE="\
Usage: ethz-vpn.sh <command>

Commands:
    setup        Install openconnect and store the credentials
    connect      Connect to the VPN (with automatic 2FA)
    disconnect   Disconnect from the VPN
    toggle       Connect if disconnected, disconnect if connected
    status       Show the connection status (exit code 1 if disconnected)
    stats        Show the traffic of the VPN interface

The credentials are stored in the macOS Keychain.
For further information visit https://github.com/bfeitknecht/ethz-vpn."

die() {
    echo "ethz-vpn: $*" >&2
    exit 1
}

confirm() {
    local response
    read -rp "$1 [y/N] " response
    [[ "$response" =~ ^[Yy]$ ]]
}

secret() {
    security find-generic-password -s "$1" -w 2>/dev/null ||
        die "cannot read keychain item '$1'. Run 'ethz-vpn.sh setup' first."
}

# True if the keychain item is missing or the user wants to replace it.
wanted() {
    ! security find-generic-password -s "$1" &>/dev/null ||
        confirm "Keychain item '$1' already exists. Replace it?"
}

# Let `security` ask for the value: an argument would be visible in `ps`.
store() {
    echo "$2"
    security add-generic-password -a "$(id -un)" -s "$1" -U -w
}

setup() {
    if ! command -v openconnect >/dev/null; then
        command -v brew >/dev/null ||
            die "openconnect not found. Install Homebrew (https://brew.sh) and run setup again."
        confirm "openconnect not found. Install it with Homebrew?" || die "setup aborted."
        brew install openconnect
    fi

    if wanted "$KEY_KURZ"; then
        local kurz
        read -rp "ETHZ username (kürzel): " kurz
        security add-generic-password -a "$(id -un)" -s "$KEY_KURZ" -U -w "$kurz"
    fi
    if wanted "$KEY_PASSWD"; then
        store "$KEY_PASSWD" "Enter the ETHZ network password (twice)."
    fi
    if wanted "$KEY_TOTP"; then
        store "$KEY_TOTP" "Enter the ETHZ TOTP secret (twice). This is the long secret, not the 6-digit code."
    fi

    echo "Setup complete. Run 'ethz-vpn.sh connect' to connect."
}

connected() {
    local pid
    pid="$(cat "$PID_FILE" 2>/dev/null)" || return 1
    [[ "$(ps -o comm= -p "$pid")" == *openconnect* ]]
}

connect() {
    local openconnect kurz passwd totp auth resolve
    if connected; then
        echo "Already connected."
        return
    fi
    openconnect="$(command -v openconnect)" ||
        die "openconnect not found. Run 'ethz-vpn.sh setup' first."
    kurz="$(secret "$KEY_KURZ")"
    passwd="$(secret "$KEY_PASSWD")"
    totp="$(secret "$KEY_TOTP" | tr -d ' ')"

    # The tunnel needs root. Ask now, before the login.
    sudo -v

    # Log in without root. The secrets go through pipes, not through arguments.
    # ETHZ accepts only the user agent "AnyConnect".
    auth="$(printf '%s\n' "$passwd" | "$openconnect" \
        --config <(printf 'token-secret=base32:%s\n' "$totp") \
        --token-mode=totp --passwd-on-stdin --non-inter --quiet \
        --useragent=AnyConnect --no-external-auth \
        --user="$kurz@$REALM.ethz.ch" --authenticate "$SERVER")" ||
        die "login failed. Run 'ethz-vpn.sh setup' to correct the credentials."

    field() { sed -n "s/^$1='\(.*\)'\$/\1/p" <<<"$auth"; }
    resolve="$(field RESOLVE)"

    # Everybody must be able to read the PID file.
    umask 022
    field COOKIE | sudo "$openconnect" \
        --cookie-on-stdin --useragent=AnyConnect \
        --servercert="$(field FINGERPRINT)" ${resolve:+--resolve="$resolve"} \
        --interface="$INTERFACE" --pid-file="$PID_FILE" \
        --background --syslog --quiet "$(field CONNECT_URL)" ||
        die "could not start the tunnel."
    echo "Connected."
}

disconnect() {
    if ! connected; then
        echo "Not connected."
        return
    fi
    sudo kill "$(cat "$PID_FILE")"
    for _ in {1..20}; do
        if ! connected; then
            echo "Disconnected."
            return
        fi
        sleep 0.5
    done
    die "openconnect did not stop."
}

status() {
    if connected; then
        echo "Connected."
    else
        echo "Disconnected."
        return 1
    fi
}

case "${1:-}" in
setup | connect | disconnect | status) "$1" ;;
toggle) if connected; then disconnect; else connect; fi ;;
stats)
    connected || die "not connected."
    netstat -b -I "$INTERFACE"
    ;;
--version) echo "ethz-vpn.sh $VERSION" ;;
-h | --help | help) echo "$HELP_MESSAGE" ;;
*)
    echo "$HELP_MESSAGE" >&2
    exit 1
    ;;
esac
