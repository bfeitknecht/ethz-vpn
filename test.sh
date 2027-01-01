#!/bin/sh
#
# Test ethz-vpn.sh with stub programs: no network, no root, no real secrets.

set -eu

dir="$(mktemp -d)"
trap 'rm -rf "$dir"' EXIT
mkdir "$dir/bin" "$dir/keys"
export DIR="$dir" PATH="$dir/bin:$PATH"

# The same script with a PID file that the test can write.
sed "s|^PID_FILE=.*|PID_FILE=\"$dir/pid\"|" ethz-vpn.sh >"$dir/ethz-vpn.sh"

stub() {
  { echo '#!/bin/sh' && cat; } >"$dir/bin/$1"
  chmod +x "$dir/bin/$1"
}
stub uname <<'EOF'
echo "$SYSTEM"
EOF
stub sudo <<'EOF'
[ "$1" = -v ] || "$@"
EOF
stub openconnect <<'EOF'
case "$*" in
--version)
  echo "OpenConnect version ${OC_VERSION:-v9.12-unknown}"
  echo "Default vpnc-script (override with --script): /etc/vpnc script"
  ;;
*--authenticate*)
  { cat && cat /dev/fd/3; } >"$DIR/login"
  [ -z "${OC_FAIL:-}" ] || { echo "$OC_FAIL" >&2 && exit 1; }
  printf "COOKIE='abc=def'\nCONNECT_URL='https://vpn.test/'\nFINGERPRINT='pin'\nRESOLVE="
  ;;
*)
  cat >"$DIR/cookie"
  for arg; do echo "$arg"; done >"$DIR/tunnel"
  ;;
esac
EOF
# keys/NAME holds the output of `security -g`, or the plain secret on Linux.
stub security <<'EOF'
case "$1" in
find-generic-password) cat "$DIR/keys/$3" >&2 2>/dev/null ;;
*) echo "$*" >>"$DIR/stored" ;;
esac
EOF
stub secret-tool <<'EOF'
case "$1" in
lookup) cat "$DIR/keys/$3" ;;
*) echo "$* $(cat)" >>"$DIR/stored" ;;
esac
EOF

# run STATUS COMMAND: run the script and check its exit code.
run() {
  status=0
  out="$(sh "$dir/ethz-vpn.sh" "$2" 2>&1)" || status=$?
  [ "$status" -eq "$1" ] || fail "$2: exit code $status"
}
fail() {
  printf 'FAIL (%s): %s\n%s\n' "$SYSTEM" "$1" "$out" >&2
  exit 1
}
contains() { case "$out" in *"$1"*) ;; *) fail "no '$1' in the output" ;; esac; }
equal() { [ "$out" = "$1" ] || fail "the output is not '$1'"; }
# keys PASSWORD: store the credentials.
keys() {
  if [ "$SYSTEM" = Darwin ]; then q='password: "' e='"'; else q='' e=''; fi
  echo "${q}user$e" >"$dir/keys/ETHZ_KUERZEL"
  echo "${q}ABCD EFGH IJ$e" >"$dir/keys/ETHZ_TOTP_TOKEN"
  echo "$1" >"$dir/keys/ETHZ_VPN_PASSWD"
}
# login PASSWORD: connect and check what openconnect gets.
login() {
  run 0 connect
  equal "Connected."
  out="$(cat "$dir/login")"
  equal "$1
token-secret=base32:ABCDEFGHIJ======"
  out="$(cat "$dir/cookie")"
  equal "webvpn=abc=def"
}

for SYSTEM in Darwin Linux; do
  export SYSTEM

  rm -f "$dir"/keys/* "$dir/stored"
  out="$(echo | sh "$dir/ethz-vpn.sh" setup 2>&1)" && fail "setup accepts an empty username"
  contains "the username is empty"
  [ ! -e "$dir/stored" ] || fail "setup stored an empty username"

  if [ "$SYSTEM" = Darwin ]; then
    keys 'password: "p"w 0x41"'
    login 'p"w 0x41'
    keys 'password: "deadbeef"'
    login 'deadbeef'
    keys 'password: 0x70C3BC5C77  "p\303\274\134w"'
    login 'pü\w'
  else
    keys 'pü\w'
    login 'pü\w'
  fi

  out="$(cat "$dir/tunnel")"
  case "$out" in *--script=*) fail "connect changes the routes" ;; esac
  run 0 split
  equal "Connected."
  out="$(cat "$dir/tunnel")"
  contains "--script=INTERNAL_IP4_DNS= "
  contains "CISCO_SPLIT_INC_0_ADDR=129.132.0.0"
  contains "'/etc/vpnc script'"

  export OC_FAIL="Failed to connect to host"
  run 1 connect
  unset OC_FAIL
  contains "Failed to connect to host"
  contains "check the connection"

  for version in v8.20 v9.01-3; do
    export OC_VERSION="$version"
    run 1 connect
    contains "9.10 or newer"
  done
  for version in v9.10 v9.21-unknown v10.00; do
    export OC_VERSION="$version"
    run 0 connect
  done
  unset OC_VERSION

  : >"$dir/pid"
  run 1 status
  equal "Disconnected."
  rm "$dir/pid"
done
echo "All tests passed."
