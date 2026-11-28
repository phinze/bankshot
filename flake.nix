{
  description = "bankshot - automatic SSH port forwarding for remote development";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs = {
    self,
    nixpkgs,
    flake-utils,
  }:
    {
      # Home Manager module
      homeManagerModules.default = { pkgs, ... }: {
        imports = [ ./nix/home-manager ];
        config._module.args.bankshotPackages = self.packages;
      };
      homeManagerModules.bankshot = self.homeManagerModules.default;

      # NixOS module (the monitor as a system service)
      nixosModules.default = { pkgs, ... }: {
        imports = [ ./nix/nixos ];
        config._module.args.bankshotPackages = self.packages;
      };
      nixosModules.bankshot = self.nixosModules.default;
    }
    // flake-utils.lib.eachDefaultSystem (system: let
      pkgs = nixpkgs.legacyPackages.${system};
    in {
      # Note: This flake provides a Nix package for bankshot.
      # Official releases are built using goreleaser (.goreleaser.yml).
      # This package definition ensures Nix users can install bankshot
      # with consistent build flags and behavior.
      packages = rec {
        bankshot = pkgs.buildGoModule rec {
          pname = "bankshot";
          version =
            if (self ? lastModifiedDate && self ? shortRev)
            then "${builtins.substring 0 8 self.lastModifiedDate}-${self.shortRev}"
            else if (self ? lastModifiedDate)
            then builtins.substring 0 8 self.lastModifiedDate
            else "dev";

          src = builtins.path { path = ./.; name = "bankshot-source"; };

          vendorHash = "sha256-GWBODI5QQb0xmiSAVmV6GzN3XmSIgTrJay5oMPvLkVY=";

          # Make ssh available for tests
          nativeBuildInputs = [pkgs.openssh];

          # Disable CGO to match goreleaser builds
          env.CGO_ENABLED = "0";

          # Build flags aligned with goreleaser configuration
          ldflags = [
            "-s"
            "-w" # Strip debug info to match goreleaser
            "-X github.com/phinze/bankshot/version.Version=${version}"
            "-X github.com/phinze/bankshot/version.Commit=${self.shortRev or self.dirtyShortRev or "unknown"}"
            "-X github.com/phinze/bankshot/version.Date=${self.lastModifiedDate or "1970-01-01"}"
            "-X github.com/phinze/bankshot/version.BuiltBy=nix"
          ];

          # Build both binaries
          subPackages = ["cmd/bankshot" "cmd/bankshotd"];

          meta = with pkgs.lib; {
            description = "Automatic SSH port forwarding for remote development";
            homepage = "https://github.com/phinze/bankshot";
            license = licenses.mit;
            maintainers = [];
            mainProgram = "bankshot";
          };
        };
        default = bankshot;
      } // pkgs.lib.optionalAttrs pkgs.stdenv.hostPlatform.isDarwin {
        bankshot-notify = pkgs.swiftPackages.stdenv.mkDerivation {
          pname = "bankshot-notify";
          version = "1.0";

          src = ./swift/BankshotNotify;

          nativeBuildInputs = [pkgs.swiftPackages.swift];

          buildPhase = ''
            swiftc \
              -O \
              -framework UserNotifications \
              -framework AppKit \
              -o bankshot-notify \
              main.swift
          '';

          installPhase = ''
            mkdir -p "$out/Applications/BankshotNotify.app/Contents/MacOS"
            cp bankshot-notify "$out/Applications/BankshotNotify.app/Contents/MacOS/"
            cp Info.plist "$out/Applications/BankshotNotify.app/Contents/Info.plist"
            mkdir -p "$out/Applications/BankshotNotify.app/Contents/Resources"
            cp BankshotNotify.icns "$out/Applications/BankshotNotify.app/Contents/Resources/"
          '';
        };

        # The menubar: recent requests that acted as the user, from
        # bankshotd's activity log. SwiftUI's MenuBarExtra and Window scenes
        # need macOS 13.
        bankshot-menu = pkgs.swiftPackages.stdenv.mkDerivation {
          pname = "bankshot-menu";
          version = "1.0";

          src = ./swift/BankshotMenu;

          nativeBuildInputs = [pkgs.swiftPackages.swift];

          buildPhase = ''
            swiftc \
              -O \
              -parse-as-library \
              -target ${pkgs.stdenv.hostPlatform.darwinArch}-apple-macos13.0 \
              -framework SwiftUI \
              -framework AppKit \
              -o bankshot-menu \
              *.swift
          '';

          installPhase = ''
            app="$out/Applications/BankshotMenu.app/Contents"
            mkdir -p "$app/MacOS" "$app/Resources"
            cp bankshot-menu "$app/MacOS/"
            cp Info.plist "$app/Info.plist"
            cp BankshotMenu.icns "$app/Resources/"
          '';

        };
      };

      apps.default = flake-utils.lib.mkApp {
        drv = self.packages.${system}.default;
      };

      devShells.default = pkgs.mkShell {
        buildInputs = with pkgs; [
          go_1_24
          gopls
          gotools
          go-tools
          golangci-lint
          delve
          goreleaser
          svu
        ];

        shellHook = ''
          echo "bankshot development environment"
          echo "Go version: $(go version)"
        '';
      };
    });
}
