{ config, pkgs, lib, una, ... }:

let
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
in
{
  home.username = lib.mkDefault "aar";
  home.homeDirectory = lib.mkDefault "/home/aar";
  home.stateVersion = "22.05";

  home.packages = [
    pkgs.autossh
    pkgs.awscli2
    pkgs.curlFull
    pkgs.dnslookup
    pkgs.emacs
    pkgs.fzf
    # Provides lib/locale/locale-archive for nix-built bash scripts so
    # LC_ALL=en_US.UTF-8 resolves (zshenv exports LOCALE_ARCHIVE from it).
    pkgs.glibcLocalesUtf8
    pkgs.gh
    pkgs.hut
    pkgs.git
    pkgs.git-crypt
    pkgs.claude-agent-acp
    pkgs.codex-acp
    (pkgs.google-cloud-sdk.withExtraComponents (with pkgs.google-cloud-sdk.components; [
      gke-gcloud-auth-plugin
      gsutil
    ]))
    pkgs.gnupg
    pkgs.htop
    pkgs.ispell
    pkgs.jet
    pkgs.jq
    pkgs.jujutsu
    pkgs.keychain
    pkgs.kubectl
    pkgs.gnumake
    pkgs.mosh
    pkgs.nodejs
    pkgs.pandoc
    pkgs.podman
    pkgs.python3
    pkgs.ripgrep
    pkgs.simple-http-server
    pkgs.tmux
    # compile takes forever... ## una.packages.${pkgs.stdenv.hostPlatform.system}.default
    pkgs.xh
    pkgs.xz

    # # It is sometimes useful to fine-tune packages, for example, by applying
    # # overrides. You can do that directly here, just don't forget the
    # # parentheses. Maybe you want to install Nerd Fonts with a limited number of
    # # fonts?
    # (pkgs.nerdfonts.override { fonts = [ "FantasqueSansMono" ]; })
  ];

  home.file = {
    ".claude/settings.defaults.json".source = ./d/claude-settings-defaults.json;
    ".gitconfig".source = ./d/gitconfig;
    ".gitconfig-datum".source = ./d/gitconfig-datum;
    ".tmux.conf".source = ./d/tmux.conf;
    ".ssh/allowed_signers".source = ./d/ssh-allowed-signers;

    "bin/gcp-env" = { source = ./d/bin/gcp-env; executable = true; };
    "bin/rand".source = ./d/bin/rand;
    "bin/oc-status" = { source = ./d/bin/oc-status; executable = true; };
    "bin/diskfree" = { source = ./d/bin/diskfree; executable = true; };
    "bin/tmux-pick" = { source = ./d/bin/tmux-pick; executable = true; };

    ".npmrc".text = ''
    prefix=${config.home.homeDirectory}/.npm
    '';

    ".config/home-manager/current-config".text = ''
      hoping to put in \$\{config.home\} at some point
    '';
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

  home.sessionVariables = {
    HM_VERSION = "THIS SHOULD GET A VALUE FROM config";
  };

  home.activation.mergeClaudeSettings = lib.hm.dag.entryAfter ["writeBoundary"] ''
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
  home.activation.bootstrapOpenCodeCli = lib.hm.dag.entryAfter ["writeBoundary"] ''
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

  programs.home-manager.enable = true;
}
