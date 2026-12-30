{ config, pkgs, lib, piPackage, datumctlPackage, ... }:

let
  profile = config.dotfiles.profile;
  isDev = profile != "core";
  isFull = profile == "full";

  # Ghostty on macOS sets TERM=xterm-ghostty, and ssh forwards TERM (but not
  # Ghostty's terminfo), so a host without Ghostty installed has no entry for
  # it and tmux exits with "missing or unsuitable terminal: xterm-ghostty".
  # ncurses 6.6 ships a close copy only under the name `ghostty`, and
  # ssh-command sessions (`ssh host tmux a`) never source zshrc, so the
  # zsh.d/01-term fallback doesn't apply to them. Compile Ghostty's own
  # entry (vendored at d/terminfo/xterm-ghostty) for the home.file symlink
  # below, keeping truecolor and undercurl instead of degrading to
  # xterm-256color.
  ghosttyTerminfo = pkgs.runCommand "xterm-ghostty-terminfo" {
    nativeBuildInputs = [ pkgs.ncurses ];
  } ''
    mkdir -p $out/share/terminfo
    tic -x -o $out/share/terminfo ${./d/terminfo/xterm-ghostty}
  '';

  # Packages on every tier: enough for a recoverable shell. Cloud, agents,
  # editors beyond vim and documentation tooling live in dev/full.
  corePackages = [
    pkgs.autossh
    pkgs.curlFull
    datumctlPackage
    pkgs.fzf
    pkgs.gh
    pkgs.git
    pkgs.git-crypt
    pkgs.htop
    pkgs.jq
    pkgs.jujutsu
    pkgs.keychain
    pkgs.gnumake
    pkgs.mosh
    pkgs.ripgrep
    pkgs.tmux
    pkgs.vim
    pkgs.xh
    pkgs.xz
  ]
  # Provides lib/locale/locale-archive for nix-built bash scripts so
  # LC_ALL=en_US.UTF-8 resolves (zshenv exports LOCALE_ARCHIVE from it).
  # glibcLocalesUtf8 evaluates to null off Linux, so gate it.
  ++ lib.optionals pkgs.stdenv.hostPlatform.isLinux [ pkgs.glibcLocalesUtf8 ];

  devPackages = [
    pkgs.emacs
    pkgs.nodejs
    pkgs.pandoc
    pkgs.python3
  ];

  fullPackages = [
    pkgs.awscli2
    pkgs.dnslookup
    pkgs.hut
    pkgs.claude-agent-acp
    pkgs.codex-acp
    (pkgs.google-cloud-sdk.withExtraComponents (with pkgs.google-cloud-sdk.components; [
      gke-gcloud-auth-plugin
      gsutil
    ]))
    pkgs.gnupg
    pkgs.ispell
    pkgs.jet
    pkgs.kubectl
    pkgs.kubelogin-oidc
    pkgs.podman
    pkgs.simple-http-server
  ];

  coreFiles = {
    ".gitconfig".source = ./d/gitconfig;
    ".gitconfig-datum".source = ./d/gitconfig-datum;
    ".tmux.conf".source = ./d/tmux.conf;
    ".ssh/allowed_signers".source = ./d/ssh-allowed-signers;

    "bin/rand".source = ./d/bin/rand;
    "bin/diskfree" = { source = ./d/bin/diskfree; executable = true; };
    "bin/free-up-space" = { source = ./d/bin/free-up-space; executable = true; };
    "bin/tmux-pick" = { source = ./d/bin/tmux-pick; executable = true; };

    ".config/home-manager/current-config".text = profile;
  } // lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
    # gpg-agent's ssh socket is advertised in the systemd user environment at
    # boot (ExecStartPost=systemctl --user set-environment) even though it
    # holds no identities, so non-zsh consumers inherit a keyless agent and
    # git signing silently fails. Mask the socket; remove this file if GPG
    # ssh keys are ever added.
    ".config/systemd/user/gpg-agent-ssh.socket".source =
      config.lib.file.mkOutOfStoreSymlink "/dev/null";

    # Make tmux accept TERM=xterm-ghostty over ssh (see ghosttyTerminfo
    # above; ncurses reads ~/.terminfo unconditionally).
    ".terminfo/x/xterm-ghostty".source =
      "${ghosttyTerminfo}/share/terminfo/x/xterm-ghostty";
  };

  devFiles = {
    ".npmrc".text = ''
      prefix=${config.home.homeDirectory}/.npm
    '';
  };

  fullFiles = {
    ".claude/settings.defaults.json".source = ./d/claude-settings-defaults.json;
    # Pi ships plan mode as an example extension, not a built-in. Link the
    # copy from the pinned pi package so it tracks pi version bumps without
    # vendoring the source here.
    ".pi/agent/extensions/plan-mode".source =
      "${piPackage}/libexec/pi/examples/extensions/plan-mode";
    "bin/gcp-env" = { source = ./d/bin/gcp-env; executable = true; };
    "bin/oc-status" = { source = ./d/bin/oc-status; executable = true; };
  };
in
{
  home.username = lib.mkDefault "aar";
  home.homeDirectory = lib.mkDefault "/home/aar";
  home.stateVersion = "22.05";

  home.packages = corePackages
    ++ lib.optionals isDev devPackages
    ++ lib.optionals isFull fullPackages;

  home.file = coreFiles // lib.optionalAttrs isDev devFiles // lib.optionalAttrs isFull fullFiles;

  home.sessionVariables = {
    HM_VERSION = "THIS SHOULD GET A VALUE FROM config";
  };

  home.activation = lib.optionalAttrs isFull {
    mergeClaudeSettings = lib.hm.dag.entryAfter ["writeBoundary"] ''
      defaults="$HOME/.claude/settings.defaults.json"
      settings="$HOME/.claude/settings.json"
      if [ -f "$defaults" ]; then
        if [ -f "$settings" ]; then
          tmp=$(${pkgs.coreutils}/bin/mktemp)
          ${pkgs.jq}/bin/jq -s '.[0] * .[1]' "$defaults" "$settings" > "$tmp" \
            && mv "$tmp" "$settings"
        else
          ${pkgs.coreutils}/bin/install -Dm644 "$defaults" "$settings"
        fi
      fi
    '';

    # opencode writes ~/.config/opencode/cli.json itself (the TUI settings dialog
    # and /themes persist to it), so it cannot be a read-only home.file symlink.
    # Merge repo defaults underneath the user's copy instead: new defaults reach
    # existing installs while anything chosen in the TUI still wins.
    bootstrapOpenCodeCli = lib.hm.dag.entryAfter ["writeBoundary"] ''
      defaults=${./d/opencode-cli.json}
      settings="$HOME/.config/opencode/cli.json"
      if [ -f "$settings" ]; then
        tmp=$(${pkgs.coreutils}/bin/mktemp)
        ${pkgs.jq}/bin/jq -s '.[0] * .[1]' "$defaults" "$settings" > "$tmp" \
          && ${pkgs.coreutils}/bin/chmod 0644 "$tmp" \
          && ${pkgs.coreutils}/bin/mv "$tmp" "$settings"
      else
        ${pkgs.coreutils}/bin/install -Dm644 "$defaults" "$settings"
      fi
    '';
  };

  programs.home-manager.enable = true;
}
