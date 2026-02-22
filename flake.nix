{
  description = "Boot-time garbage collection of old NixOS generations";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-25.11";
  };

  outputs =
    { self, nixpkgs, ... }:
    let
      # NixOS modules are linux-only, but check on both supported architectures
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems = nixpkgs.lib.genAttrs systems;
    in
    {
      nixosModules.default = import ./module.nix;
      nixosModules.boot-gc = import ./module.nix;

      formatter = forAllSystems (system: nixpkgs.legacyPackages.${system}.nixfmt-tree);

      checks = forAllSystems (system: {
        default =
          (nixpkgs.lib.nixosSystem {
            inherit system;
            modules = [
              self.nixosModules.default
              {
                services.boot-gc = {
                  enable = true;
                  keep = 3;
                  delay = "1h";
                };
                # Minimal config to make NixOS evaluation happy
                boot.loader.grub.device = "nodev";
                fileSystems."/" = {
                  device = "none";
                  fsType = "tmpfs";
                };
                system.stateVersion = "25.11";
              }
            ];
          }).config.system.build.toplevel;
      });
    };
}
