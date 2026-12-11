{ config, pkgs, lib, ... }:

let
  isDev = config.dotfiles.profile != "core";
in
{
  home.packages = lib.optionals isDev [
    pkgs.babashka
    pkgs.clojure
    pkgs.leiningen
  ];

  home.file = lib.optionalAttrs isDev {
    ".lein/profiles.clj".source = ./d/lein/profiles.clj;
  };
}
