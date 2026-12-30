{
  description = "ethz-vpn: development tools";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { nixpkgs, ... }:
    let
      systems = [
        "aarch64-darwin"
        "x86_64-linux"
        "aarch64-linux"
      ];
      shell =
        pkgs:
        pkgs.mkShellNoCC {
          packages =
            with pkgs;
            [
              just
              nixfmt
              openconnect
              shellcheck
              shfmt
              unixtools.xxd # macOS has it; the tests need it
            ]
            ++ lib.optional stdenv.hostPlatform.isLinux libsecret;
        };
    in
    {
      devShells = nixpkgs.lib.genAttrs systems (system: {
        default = shell nixpkgs.legacyPackages.${system};
      });
    };
}
