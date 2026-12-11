{
  description = "My Home Manager configuration";

  nixConfig = {
    extra-substituters = [
      "https://cache.numtide.com"
      "https://cache.nixos.org"
      "https://nix-community.cachix.org"
    ];
    extra-trusted-public-keys = [
      "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
      "cache.nixos.org-1:6NCHd0Y9XMDA9/4lQpJzN3fPXMmHIvWtGBJpvGm0w1g="
      "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
    ];
  };

  inputs = {
    # Track the nixpkgs rev llm-agents pins, so every input shares one nixpkgs
    # and llm-agents packages (codex, herdr, ...) come prebuilt from
    # cache.numtide.com. Keep the nixpkgs pin aligned with llm-agents: codex
    # uses aws-lc, and newer nixpkgs dropped its openssl.pc compat file, so a
    # nixpkgs rev newer than llm-agents' breaks the build.
    nixpkgs.follows = "llm-agents/nixpkgs";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    una-src = {
      url = "github:jwiegley/una";
      flake = false;
    };
    zigutils = {
      url = "github:drewr/zigutils";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    datumctl = {
      url = "github:datum-cloud/datumctl";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    yolo = {
      url = "github:drewr/yolo";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.zigutils.follows = "zigutils";
    };
    llm-agents.url = "github:numtide/llm-agents.nix";
    # Use the git scheme (not github:) because jolt's flake declares
    # `inputs.self.submodules = true`, which the github fetcher rejects
    # (NixOS/nix#13571). The git+https fetcher supports submodules.
    jolt = {
      url = "git+https://github.com/jolt-lang/jolt";
      # Note: jolt's flake only exposes packages for x86_64-linux and
      # aarch64-darwin; aarch64-linux is not supported upstream.
      inputs.nixpkgs.follows = "nixpkgs";
    };
    iets = {
      url = "github:numtide/iets";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { self, nixpkgs, home-manager, una-src, zigutils, datumctl, yolo, llm-agents, jolt, iets }:
  let
    homeModules = [
      ./default.nix
      ./util.nix
      ./clojure.nix
      ./janet.nix
      ./desktop.nix
      ./network.nix
      ./rex.nix
      ./cmd-key-happy.nix
    ];

    # ghc910 is nixpkgs' default GHC, so its libraries come from cache.nixos.org.
    buildUna = pkgs: pkgs.haskell.packages.ghc910.callCabal2nix "una" una-src {};
    mkUnaPackage = system: buildUna nixpkgs.legacyPackages.${system};

    # OpenCode 2.x as eg opencode2; provide an `opencode` alias so existing
    # invocations keep working.
    mkOpendcode2 = pkgs: llmAgents: let
      oc2 = llmAgents.packages.${pkgs.stdenv.hostPlatform.system}.opencode2;
    in pkgs.symlinkJoin {
      name = "opencode";
      paths = [ oc2 ];
      postBuild = ''
        ln -s ${oc2}/bin/opencode2 $out/bin/opencode
      '';
    };

    # jolt's flake only exposes packages for x86_64-linux and aarch64-darwin;
    # aarch64-linux is not supported upstream, so return null there and filter
    # nulls out of the package lists below.
    mkJoltPackage = (import ./jolt.nix { inherit nixpkgs jolt; });

    mkHomeConfig = system: username: unaPackage: extraModules:
      let
        pkgs = import nixpkgs { system = system; config.allowUnfree = true; };
        homeDirectory =
          if pkgs.stdenv.hostPlatform.isDarwin
          then "/Users/${username}"
          else "/home/${username}";
      in
      home-manager.lib.homeManagerConfiguration {
        inherit pkgs;
        modules = homeModules ++ extraModules ++ [
          {
            home.packages = builtins.filter (p: p != null) [
              unaPackage
              zigutils.packages.${pkgs.stdenv.hostPlatform.system}.zsh-nix-env
              zigutils.packages.${pkgs.stdenv.hostPlatform.system}.gitclone
              zigutils.packages.${pkgs.stdenv.hostPlatform.system}.tmphttp
              zigutils.packages.${pkgs.stdenv.hostPlatform.system}.zsh-hist
              llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.claude-code
              datumctl.packages.${pkgs.stdenv.hostPlatform.system}.default
              yolo.packages.${pkgs.stdenv.hostPlatform.system}.default
              llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.antigravity-cli
              llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.codex
              llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.pi
              llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.pi-acp
              llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.herdr
              (mkOpendcode2 pkgs llm-agents)
              (mkJoltPackage pkgs.stdenv.hostPlatform.system)
              iets.packages.${pkgs.stdenv.hostPlatform.system}.default
            ];
            home.username = username;
            home.homeDirectory = homeDirectory;
          }
        ];
        extraSpecialArgs = {
          una = unaPackage;
        };
      };

    systems = {
      aarch64-darwin = mkUnaPackage "aarch64-darwin";
      x86_64-linux = mkUnaPackage "x86_64-linux";
      aarch64-linux = mkUnaPackage "aarch64-linux";
    };
  in {
    homeManagerModules.default = { pkgs, ... }: {
      imports = homeModules;
      home.packages = builtins.filter (p: p != null) [
        (buildUna pkgs)
        zigutils.packages.${pkgs.stdenv.hostPlatform.system}.zsh-nix-env
        zigutils.packages.${pkgs.stdenv.hostPlatform.system}.gitclone
        zigutils.packages.${pkgs.stdenv.hostPlatform.system}.tmphttp
        zigutils.packages.${pkgs.stdenv.hostPlatform.system}.zsh-hist
        llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.claude-code
        datumctl.packages.${pkgs.stdenv.hostPlatform.system}.default
        yolo.packages.${pkgs.stdenv.hostPlatform.system}.default
        llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.antigravity-cli
        llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.codex
        llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.pi
        llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.pi-acp
        llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.herdr
        (mkOpendcode2 pkgs llm-agents)
        (mkJoltPackage pkgs.stdenv.hostPlatform.system)
        iets.packages.${pkgs.stdenv.hostPlatform.system}.default
      ];
      _module.args.una = buildUna pkgs;
    };

    homeConfigurations = {
      "aar@aarch64-darwin" = mkHomeConfig "aarch64-darwin" "aar" systems.aarch64-darwin [];
      "drewr@aarch64-darwin" = mkHomeConfig "aarch64-darwin" "drewr" systems.aarch64-darwin [];

      "aar@x86_64-linux" = mkHomeConfig "x86_64-linux" "aar" systems.x86_64-linux [];
      "drewr@x86_64-linux" = mkHomeConfig "x86_64-linux" "drewr" systems.x86_64-linux [];

      "aar@aarch64-linux" = mkHomeConfig "aarch64-linux" "aar" systems.aarch64-linux [];
      "drewr@aarch64-linux" = mkHomeConfig "aarch64-linux" "drewr" systems.aarch64-linux [];
    };
  };
}
