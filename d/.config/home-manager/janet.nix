{ config, pkgs, lib, ... }:

let
  isDev = config.dotfiles.profile != "core";
in
{
  home.packages = lib.optionals isDev [
    pkgs.janet
    pkgs.jpm
  ];
}
