{ pkgs, ... }:

{
  home.packages = [
    pkgs.janet
    pkgs.jpm
  ];
}
