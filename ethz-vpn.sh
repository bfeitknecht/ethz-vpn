#!/bin/sh
#
# Connect to the ETHZ VPN with openconnect, on macOS and Linux.
# This file is POSIX sh: do not use bash features.

set -eu

VERSION="v0.3.0"
KEY_KURZ="ETHZ_KUERZEL"      # stored secret: ETHZ username (kürzel)
KEY_PASSWD="ETHZ_VPN_PASSWD" # stored secret: ETHZ network password
KEY_TOTP="ETHZ_TOTP_TOKEN"   # stored secret: ETHZ TOTP secret (base32)
REALM="student-net"
SERVER="https://sslvpn.ethz.ch/$REALM"
PID_FILE="/var/run/ethz-vpn.pid"
route_script="" # empty: use the routes of the server

HELP_MESSAGE="\
Usage: ethz-vpn.sh <command>

Commands:
    setup        Store the credentials (macOS: also install openconnect)
    connect      Connect to the VPN (with automatic 2FA)
    split        Connect, but use the VPN only for ETHZ addresses
    disconnect   Disconnect from the VPN
    toggle       Connect if disconnected, disconnect if connected
    status       Show the connection status (exit code 1 if disconnected)
    stats        Show the traffic of the VPN interface

The credentials are stored in the macOS Keychain or the Linux keyring.
For further information visit https://github.com/bfeitknecht/ethz-vpn."

die() {
  echo "ethz-vpn: $*" >&2
  exit 1
}

# The parts that differ between the systems:
#   lookup KEY          print a stored secret
#   store KEY [VALUE]   store a secret; without VALUE, the tool asks for it,
#                       because an argument would be visible in `ps`
case "$(uname)" in
Darwin)
  INTERFACE="utun193" # macOS permits only the name utun<number>
  # `security -w` prints a secret with umlauts as hex, without a mark. `-g` marks
  # it: password: "abc" or password: 0x61C3BC  "a\303\274" (on stderr).
  lookup() {
    item="$(security find-generic-password -s "$1" -g 2>&1 >/dev/null)" || return 1
    item="${item#*password: }"
    case "$item" in
    0x*)
      item="${item#0x}"
      printf "%s" "${item%% *}" | xxd -r -p
      ;;
    *)
      item="${item#\"}"
      printf "%s\n" "${item%\"}"
      ;;
    esac
  }
  store() { security add-generic-password -a "$(id -un)" -s "$1" -U -w ${2:+"$2"}; }
  stats() { netstat -b -I "$INTERFACE"; }
  ;;
Linux)
  INTERFACE="ethz-vpn"
  lookup() { secret-tool lookup service "$1"; }
  store() {
    if [ $# -gt 1 ]; then
      printf '%s' "$2" | secret-tool store --label="$1" service "$1"
    else
      secret-tool store --label="$1" service "$1"
    fi
  }
  stats() { ip -s link show dev "$INTERFACE"; }
  ;;
*) die "only macOS and Linux are supported." ;;
esac

confirm() {
  printf '%s [y/N] ' "$1"
  read -r response
  case "$response" in [Yy]) ;; *) return 1 ;; esac
}

secret() {
  lookup "$1" 2>/dev/null || die "cannot read the secret '$1'. Run 'ethz-vpn.sh setup' first."
}

# The option --no-external-auth is new in openconnect 9.10. Before 9.10 came 9.01.
check_version() {
  case "$(LC_ALL=C openconnect --version)" in
  "OpenConnect version v"[0-8].* | "OpenConnect version v9.0"*)
    die "openconnect is too old. Install version 9.10 or newer."
    ;;
  esac
}

# True if the secret is missing or the user wants to replace it.
wanted() {
  ! lookup "$1" >/dev/null 2>&1 || confirm "'$1' is already stored. Replace it?"
}

setup() {
  if [ "$(uname)" = Linux ]; then
    command -v secret-tool >/dev/null ||
      die "secret-tool not found. Install it with your package manager (libsecret-tools or libsecret)."
    command -v openconnect >/dev/null ||
      die "openconnect not found. Install it with your package manager."
  elif ! command -v openconnect >/dev/null; then
    command -v brew >/dev/null ||
      die "openconnect not found. Install Homebrew (https://brew.sh) and run setup again."
    confirm "openconnect not found. Install it with Homebrew?" || die "setup aborted."
    brew install openconnect
  fi
  check_version

  if wanted "$KEY_KURZ"; then
    printf 'ETHZ username (kürzel): '
    read -r kurz
    # With an empty value, `security` asks for a password and stores it here.
    [ -n "$kurz" ] || die "the username is empty."
    store "$KEY_KURZ" "$kurz"
  fi
  if wanted "$KEY_PASSWD"; then
    echo "Enter the ETHZ network password."
    store "$KEY_PASSWD"
  fi
  if wanted "$KEY_TOTP"; then
    echo "Enter the ETHZ TOTP secret. This is the long secret, not the 6-digit code."
    store "$KEY_TOTP"
  fi

  echo "Setup complete. Run 'ethz-vpn.sh connect' to connect."
}

connected() {
  pid="$(cat "$PID_FILE" 2>/dev/null)" || return 1
  case "$(ps -o comm= -p "$pid" 2>/dev/null)" in *openconnect*) ;; *) return 1 ;; esac
}

# Print one value from the output of `openconnect --authenticate`.
field() {
  printf '%s\n' "$auth" | sed -n "s/^$1='\(.*\)'\$/\1/p"
}

connect() {
  if connected; then
    echo "Already connected."
    return
  fi
  openconnect="$(command -v openconnect)" ||
    die "openconnect not found. Run 'ethz-vpn.sh setup' first."
  check_version
  kurz="$(secret "$KEY_KURZ")"
  passwd="$(secret "$KEY_PASSWD")"
  totp="$(secret "$KEY_TOTP")"
  totp="$(printf '%s' "$totp" | tr -d ' ')"
  # openconnect before 9.21 needs the base32 padding
  while [ $((${#totp} % 8)) -ne 0 ]; do totp="$totp="; done

  # The tunnel needs root. Ask now, before the login.
  sudo -v

  # Log in without root. The secrets go through file descriptors, not through
  # arguments. ETHZ accepts only the user agent "AnyConnect". The exit code is 1
  # for each fault, but openconnect prints the cause.
  auth="$(
    printf '%s\n' "$passwd" | "$openconnect" --config /dev/fd/3 \
      --token-mode=totp --passwd-on-stdin --non-inter --quiet \
      --useragent=AnyConnect --no-external-auth \
      --user="$kurz@$REALM.ethz.ch" --authenticate "$SERVER" 3<<EOF
token-secret=base32:$totp
EOF
  )" || die "login failed. openconnect shows the cause above.
If it is the network, check the connection and try again.
If it is the credentials, run 'ethz-vpn.sh setup' to correct them."
  resolve="$(field RESOLVE)"
  # openconnect can print the cookie without its name. It then misreads a
  # cookie that contains "=".
  cookie="$(field COOKIE)"
  case "$cookie" in *webvpn=*) ;; *) cookie="webvpn=$cookie" ;; esac

  # Everybody must be able to read the PID file.
  umask 022
  printf '%s\n' "$cookie" | sudo "$openconnect" \
    --cookie-on-stdin --useragent=AnyConnect \
    --servercert="$(field FINGERPRINT)" ${resolve:+--resolve="$resolve"} \
    --interface="$INTERFACE" --pid-file="$PID_FILE" \
    ${route_script:+--script="$route_script"} \
    --background --syslog --quiet "$(field CONNECT_URL)" ||
    die "could not start the tunnel."
  echo "Connected."
}

# The server sends a route for all traffic. Packets of another VPN, for example
# Tailscale, do not fit in this tunnel. Here only the ETHZ networks use it, and
# DNS and IPv6 do not change. vpnc-script reads these variables.
split() {
  helper="$(LC_ALL=C openconnect --version | sed -n 's/^Default vpnc-script.*: //p')"
  [ -n "$helper" ] || die "openconnect has no default vpnc-script."
  route_script="INTERNAL_IP4_DNS= INTERNAL_IP6_ADDRESS= INTERNAL_IP6_NETMASK= CISCO_SPLIT_INC=2 \
CISCO_SPLIT_INC_0_ADDR=129.132.0.0 CISCO_SPLIT_INC_0_MASK=255.255.0.0 CISCO_SPLIT_INC_0_MASKLEN=16 \
CISCO_SPLIT_INC_1_ADDR=82.130.64.0 CISCO_SPLIT_INC_1_MASK=255.255.192.0 CISCO_SPLIT_INC_1_MASKLEN=18 \
'$helper'"
  connect
}

disconnect() {
  if ! connected; then
    echo "Not connected."
    return
  fi
  sudo kill "$pid"
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    sleep 1
    if ! connected; then
      echo "Disconnected."
      return
    fi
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
setup | connect | split | disconnect | status) "$1" ;;
toggle) if connected; then disconnect; else connect; fi ;;
stats)
  connected || die "not connected."
  stats
  ;;
--version) echo "ethz-vpn.sh $VERSION" ;;
-h | --help | help) echo "$HELP_MESSAGE" ;;
*)
  echo "$HELP_MESSAGE" >&2
  exit 1
  ;;
esac
