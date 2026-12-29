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
    iets = {
      url = "github:numtide/iets";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { self, nixpkgs, home-manager, una-src, zigutils, datumctl, yolo, llm-agents, iets }:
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

    # zigutils shell integration (zsh-nix-env, gitclone, tmphttp, zsh-hist) is
    # load-bearing for zsh, so it ships in every profile.
    zigutilsPackages = pkgs:
      map (name: zigutils.packages.${pkgs.stdenv.hostPlatform.system}.${name})
        [ "zsh-nix-env" "gitclone" "tmphttp" "zsh-hist" ];

    # Core machines (e.g. low-power fury) get datumctl's pinned official
    # GoReleaser release instead of compiling the Go/k8s dependency closure
    # from source. Full/dev keep the flake package so they track the pinned
    # datumctl flake input.
    datumctlRelease = pkgs: let
      version = "0.25.0";
      tag = "v${version}";
      system = pkgs.stdenv.hostPlatform.system;
      assets = {
        x86_64-linux = {
          asset = "datumctl_Linux_x86_64.tar.gz";
          hash = "sha256-0JDKNycGkwnS9ohhxx33duU/XsmesHkVHhGN0QJVJdg=";
        };
        aarch64-linux = {
          asset = "datumctl_Linux_arm64.tar.gz";
          hash = "sha256-33Ca2Phcji6LtAF3yAJgqrjM/QsoeB602b+NOR0lMsw=";
        };
        x86_64-darwin = {
          asset = "datumctl_Darwin_x86_64.tar.gz";
          hash = "sha256-RNB+DIj1fMQvDLhSO37/BhR01+4sMRe4ZLwoRBastDg=";
        };
        aarch64-darwin = {
          asset = "datumctl_Darwin_arm64.tar.gz";
          hash = "sha256-6FyhblPUYXgxKVJl2xy7+UDuS6J1B9nOUc/uyJkdXHY=";
        };
      };
      inherit (assets.${system}) asset hash;
    in pkgs.stdenvNoCC.mkDerivation {
      pname = "datumctl";
      inherit version;
      src = pkgs.fetchurl {
        url = "https://github.com/datum-cloud/datumctl/releases/download/${tag}/${asset}";
        inherit hash;
      };
      sourceRoot = ".";
      dontConfigure = true;
      dontBuild = true;
      installPhase = ''
        runHook preInstall
        install -Dm755 datumctl $out/bin/datumctl
        if [ -d share ]; then cp -r share $out/; fi
        if [ -f LICENSE ]; then install -Dm644 LICENSE $out/share/doc/datumctl/LICENSE; fi
        if [ -f NOTICE ]; then install -Dm644 NOTICE $out/share/doc/datumctl/NOTICE; fi
        runHook postInstall
      '';
      meta = with lib; {
        description = "A CLI for interacting with the Datum platform";
        homepage = "https://www.datum.net/docs/quickstart/datumctl/";
        license = licenses.asl20;
        mainProgram = "datumctl";
      };
    };

    # Everything beyond the zigutils tools: agents, cloud CLIs and una.
    # Full tier only. datumctl is in corePackages (default.nix).
    fullOnlyPackages = pkgs: unaPackage:
      let
        system = pkgs.stdenv.hostPlatform.system;
      in
      [
        llm-agents.packages.${system}.claude-code
        yolo.packages.${system}.default
        llm-agents.packages.${system}.antigravity-cli
        llm-agents.packages.${system}.codex
        llm-agents.packages.${system}.pi
        llm-agents.packages.${system}.pi-acp
        llm-agents.packages.${system}.herdr
        llm-agents.packages.${system}.herdr-core
        (mkOpendcode2 pkgs llm-agents)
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
            home.packages = zigutilsPackages pkgs
              ++ lib.optionals (profile == "full") (fullOnlyPackages pkgs unaPackage);
            home.username = username;
            home.homeDirectory = homeDirectory;
          }
        ];
        extraSpecialArgs = {
          una = unaPackage;
          piPackage = llm-agents.packages.${system}.pi;
          datumctlPackage =
            if profile == "core"
            then datumctlRelease pkgs
            else datumctl.packages.${system}.default;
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
      home.packages =
        zigutilsPackages pkgs
        ++ fullOnlyPackages pkgs (buildUna pkgs);
      _module.args.una = buildUna pkgs;
      _module.args.piPackage =
        llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.pi;
      _module.args.datumctlPackage =
        datumctl.packages.${pkgs.stdenv.hostPlatform.system}.default;
      # profiles.nix defaults dotfiles.profile to "full", so external
      # consumers of homeManagerModules.default get the same config as before.
    };

    homeConfigurations =
      mkConfigsFor "aarch64-darwin" systems.aarch64-darwin
      // mkConfigsFor "x86_64-linux" systems.x86_64-linux
      // mkConfigsFor "aarch64-linux" systems.aarch64-linux;
  };
}
