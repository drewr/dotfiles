{ lib, pkgs, ... }:

# cmd-key-happy swaps cmd and alt in the apps listed here, one name per line
# (the name macOS reports for the running app). macOS only.
{
  config = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
    home.file."Library/Application Support/com.frobware.cmd-key-happy/config".source =
      ./d/cmd-key-happy/config;
  };
}
