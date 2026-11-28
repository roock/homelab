{
  description = "Homelab NixOS server configurations";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";
    home-manager = {
      # Match the Home Manager branch to the Nixpkgs branch above.
      url = "github:nix-community/home-manager/release-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { self, nixpkgs, home-manager, sops-nix, ... }:
    let
      system = "x86_64-linux";

      # Every directory under servers/ that contains a configuration.nix is a host.
      serverNames = builtins.attrNames (
        nixpkgs.lib.filterAttrs
          (name: type: type == "directory" && builtins.pathExists (./servers + "/${name}/configuration.nix"))
          (builtins.readDir ./servers)
      );

      mkServer = name: nixpkgs.lib.nixosSystem {
        inherit system;
        specialArgs = { inherit self; };
        modules = [
          home-manager.nixosModules.home-manager
          ./modules/common.nix
          (./servers + "/${name}/configuration.nix")
          { networking.hostName = name; }
        ] ++ nixpkgs.lib.optional (name == "tintifax") sops-nix.nixosModules.sops;
      };
    in
    {
      nixosConfigurations = nixpkgs.lib.genAttrs serverNames mkServer;
      checks = nixpkgs.lib.genAttrs [ system "aarch64-linux" ] (checkSystem: {
        tintifax-tls = import ./tests/tintifax-tls.nix {
          config = self.nixosConfigurations.tintifax.config;
          pkgs = nixpkgs.legacyPackages.${checkSystem};
          lib = nixpkgs.lib;
        };
      });
    };
}
