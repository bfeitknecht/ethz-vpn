# ETHZ VPN

Little script for managing the ETHZ VPN on macOS.

It uses the open-source client [OpenConnect](https://www.infradead.org/openconnect/). The Cisco Secure Client is not necessary.


## Dependencies

- `openconnect`: if it is missing, `setup` installs it with [Homebrew](https://brew.sh).
- The ETHZ TOTP secret: the long secret behind the QR code of your authenticator app, not the 6-digit code. The script makes the codes from it.

The native `security` utility stores the credentials in the macOS Keychain. The TOTP secret is then on the same computer as the password, so lock your screen.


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
./ethz-vpn.sh connect    # or disconnect, toggle, status, stats
```

`connect` and `disconnect` use `sudo`, because the tunnel needs root. Run `setup` again to change the credentials.

The script is for students (`student-net`). For staff, change `REALM` in the script to `staff-net`.
