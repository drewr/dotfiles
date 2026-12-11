{ config, pkgs, lib, ... }:

# Desktop media packages and X11/ghostty dotfiles. Full tier only; on a
# headless box they are dead weight.
let
  isFull = config.dotfiles.profile == "full";
in
{
  home.packages = lib.optionals isFull [
    pkgs.ffmpeg
    pkgs.jackett
    pkgs.mpv
    pkgs.msmtp
    pkgs.python3Packages.grip
    pkgs.qbittorrent
  ];

  home.file = lib.optionalAttrs isFull {
    ".Xresources".source = ./d/X11/Xresources;
    ".Xmodmap".source = ./d/X11/Xmodmap;
    ".Xdefaults".source = ./d/X11/Xdefaults;
    ".xinitrc".source = ./d/X11/xinitrc;
    ".config/ghostty/config".source = ./d/ghostty.conf;
  };
}
