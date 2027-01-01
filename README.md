# ETHZ VPN

Little script for managing the ETHZ VPN on macOS and Linux. It is POSIX `sh`, so it does not need a specific shell.

It uses the open-source client [OpenConnect](https://www.infradead.org/openconnect/). The Cisco Secure Client is not necessary.


## Dependencies

- `openconnect` 9.10 or newer: on macOS, `setup` installs it with [Homebrew](https://brew.sh) if it is missing. On Linux, install it with your package manager.
- Linux only: `secret-tool` (package `libsecret-tools` or `libsecret`) and a running keyring, for example GNOME Keyring or KWallet.
- The ETHZ TOTP secret: the long secret behind the QR code of your authenticator app, not the 6-digit code. The script makes the codes from it.

The credentials are stored in the macOS Keychain (`security`) or the Linux keyring (`secret-tool`). The TOTP secret is then on the same computer as the password, so lock your screen.


## Installation

Just clone this repository. A setup subcommand is provided for convenience.

```zsh
git clone https://github.com/bfeitknecht/ethz-vpn
cd ethz-vpn
./ethz-vpn.sh setup
# ...
echo "alias vpn=$(pwd)/ethz-vpn.sh" >> ~/.zshrc # or similar for your shell
```


## Usage

```zsh
./ethz-vpn.sh connect    # or split, disconnect, toggle, status, stats
```

`connect` sends all traffic through the VPN. `split` sends only the traffic to ETHZ addresses, for example Moodle. Use it together with Tailscale or another VPN. Use `connect` for publishers that check for an ETHZ address.

`connect`, `split` and `disconnect` use `sudo`, because the tunnel needs root. Run `setup` again to change the credentials.

The script is for students (`student-net`). For staff, change `REALM` in the script to `staff-net`.

## License

[MIT](LICENSE).
