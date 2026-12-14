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
    # EXPERIMENT: newest nixpkgs-unstable, shared with llm-agents so every
    # input uses one nixpkgs. Older nixpkgs (81aaf405 and later up to the
    # babashka/GraalVM fix) broke babashka; see git log. Codex may break on
    # this rev (aws-lc openssl.pc); revert to llm-agents/nixpkgs if so.
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    una-src = {
      url = "github:jwiegley/una";
      flake = false;
    };
    zigutils = {
      # Moved to sourcehut; the flake there serves prebuilt packages from
      # release artifacts (no Zig toolchain needed downstream).
      url = "git+https://git.sr.ht/~drewr/zigutils";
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
    llm-agents = {
      url = "github:numtide/llm-agents.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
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
    lib = nixpkgs.lib;

    # Build profiles (see profiles.nix): core ⊂ dev ⊂ full. The module list is
    # static; each module gates its payload on config.dotfiles.profile.
    homeModules = [
      ./profiles.nix
      ./default.nix
      ./util.nix
      ./clojure.nix
      ./janet.nix
      ./desktop.nix
      ./network.nix
      ./rex.nix
      ./cmd-key-happy.nix
    ];

    # ghc910 is nixpkgs' default GHC, so the compiler and its libraries come
    # prebuilt from cache.nixos.org; only una's own sources compile locally.
    # Keep it that way — building GHC on a low-power machine is unacceptable.
    # Una is full-tier only; core and dev pull in no Haskell at all.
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

    # zigutils shell integration (zsh-nix-env, gitclone, tmphttp, zsh-hist) is
    # load-bearing for zsh, so it ships in every profile.
    zigutilsPackages = pkgs:
      map (name: zigutils.packages.${pkgs.stdenv.hostPlatform.system}.${name})
        [ "zsh-nix-env" "gitclone" "tmphttp" "zsh-hist" ];

    # Everything beyond the zigutils tools: agents, cloud CLIs, jolt and una.
    # Full tier only.
    fullOnlyPackages = pkgs: unaPackage:
      let
        system = pkgs.stdenv.hostPlatform.system;
      in
      [
        llm-agents.packages.${system}.claude-code
        datumctl.packages.${system}.default
        yolo.packages.${system}.default
        llm-agents.packages.${system}.antigravity-cli
        llm-agents.packages.${system}.codex
        llm-agents.packages.${system}.pi
        llm-agents.packages.${system}.pi-acp
        llm-agents.packages.${system}.herdr
        llm-agents.packages.${system}.herdr-core
        (mkOpendcode2 pkgs llm-agents)
        (mkJoltPackage pkgs.stdenv.hostPlatform.system)
        iets.packages.${system}.default
        unaPackage
      ];

    mkHomeConfig = system: username: unaPackage: profile:
      let
        pkgs = import nixpkgs { system = system; config.allowUnfree = true; };
        homeDirectory =
          if pkgs.stdenv.hostPlatform.isDarwin
          then "/Users/${username}"
          else "/home/${username}";
      in
      home-manager.lib.homeManagerConfiguration {
        inherit pkgs;
        modules = homeModules ++ [
          { dotfiles.profile = profile; }
          {
            home.packages = builtins.filter (p: p != null)
              (zigutilsPackages pkgs
                ++ lib.optionals (profile == "full") (fullOnlyPackages pkgs unaPackage));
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

    users = [ "aar" "drewr" ];

    profiles = [ "full" "dev" "core" ];

    # <user>@<system> is the full profile (the historical name, so existing
    # invocations keep working); -dev and -core are the smaller tiers.
    mkConfigsFor = system: unaPackage:
      builtins.listToAttrs (
        builtins.concatMap (user: map (profile: {
          name = if profile == "full"
            then "${user}@${system}"
            else "${user}@${system}-${profile}";
          value = mkHomeConfig system user unaPackage profile;
        }) profiles) users);
  in {
    homeManagerModules.default = { pkgs, ... }: {
      imports = homeModules;
      home.packages = builtins.filter (p: p != null) (
        zigutilsPackages pkgs
        ++ fullOnlyPackages pkgs (buildUna pkgs));
      _module.args.una = buildUna pkgs;
      # profiles.nix defaults dotfiles.profile to "full", so external
      # consumers of homeManagerModules.default get the same config as before.
    };

    homeConfigurations =
      mkConfigsFor "aarch64-darwin" systems.aarch64-darwin
      // mkConfigsFor "x86_64-linux" systems.x86_64-linux
      // mkConfigsFor "aarch64-linux" systems.aarch64-linux;
  };
}
