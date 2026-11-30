{
  description = "Raj's Home manager";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    nixpkgsUnstable.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    darwin = {
      url = "github:nix-darwin/nix-darwin/nix-darwin-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nix-homebrew.url = "github:zhaofengli/nix-homebrew";
    # Private repo — ssh URL so the fetcher uses the git remote (agent/key) and
    # not the GitHub API, which 404s without a token.
    tokmeter = {
      url = "git+ssh://git@github.com/rajrajhans/tokmeter?ref=main";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = inputs @ { self, nixpkgs, home-manager, nixpkgsUnstable, darwin, nix-homebrew, tokmeter, ... }:
    let
      # Carry a one-line patch against gitstatusd: pass force=1 to
      # git_index_read_ex so we always re-parse the index instead of trusting
      # libgit2's broken stat-based change detection. Without this, p10k's vcs
      # segment shows phantom staged/unstaged after `git commit` rewrites the
      # index from another process. See nixpkgs/patches/gitstatus-force-index-reload.patch.
      gitstatusOverlay = final: prev: {
        gitstatus = prev.gitstatus.overrideAttrs (old: {
          patches = (old.patches or []) ++ [
            ./nixpkgs/patches/gitstatus-force-index-reload.patch
          ];
        });
      };
    in {
    homeConfigurations = {
      mbp = home-manager.lib.homeManagerConfiguration {
        pkgs = import nixpkgs {
          system = "aarch64-darwin";
          config.allowUnfree = true;
          overlays = [
            (final: prev: {
              direnv = prev.direnv.overrideAttrs (old: {
                env = (old.env or {}) // { CGO_ENABLED = "1"; };
              });
            })
            gitstatusOverlay
          ];
        };
        modules = [ ./nixpkgs/home-manager/mbp.nix ];
        extraSpecialArgs = {
          pkgsUnstable = inputs.nixpkgsUnstable.legacyPackages.aarch64-darwin;
          tokmeter = inputs.tokmeter.packages.aarch64-darwin.default;
        };
      };

      server = home-manager.lib.homeManagerConfiguration {
        pkgs = import nixpkgs {
          system = "x86_64-linux";
          config.allowUnfree = true;
          overlays = [ gitstatusOverlay ];
        };
        modules = [ ./nixpkgs/home-manager/server.nix ];
        extraSpecialArgs = {
          pkgsUnstable = inputs.nixpkgsUnstable.legacyPackages.x86_64-linux;
          tokmeter = inputs.tokmeter.packages.x86_64-linux.default;
        };
      };

      # A dev box whose ~/.zshrc and direnvrc are owned by its own tooling:
      # nix run home-manager -- switch --impure --flake .#box
      box = home-manager.lib.homeManagerConfiguration {
        pkgs = import nixpkgs {
          system = "x86_64-linux";
          config.allowUnfree = true;
          overlays = [ gitstatusOverlay ];
        };
        modules = [ ./nixpkgs/home-manager/box.nix ];
        extraSpecialArgs = { pkgsUnstable = inputs.nixpkgsUnstable.legacyPackages.x86_64-linux; };
      };
    };

    darwinConfigurations = {
      # nix build .#darwinConfigurations.mbp2021.system
      # ./result/sw/bin/darwin-rebuild switch --flake .
      mbp = darwin.lib.darwinSystem {
        system = "aarch64-darwin";
        modules = [
          ./nixpkgs/darwin/configuration.nix
          nix-homebrew.darwinModules.nix-homebrew
          {
            nix-homebrew = {
              enable = true;
              enableRosetta = false;
              user = "rajrajhans";
              autoMigrate = true;
            };
          }
        ];
        inputs = { inherit darwin nixpkgs; };
      };
    };
  };
}
