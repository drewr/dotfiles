{ lib, pkgs, ... }:

# cmd-key-happy swaps cmd and alt in the apps listed here, one name per line
# (the name macOS reports for the running app). macOS only.
#
# cmd-key-happy refuses a symlinked config ("Not a regular file"), so copy it
# into place on activation rather than linking it with home.file. Runs after
# linkGeneration so a symlink left by an older generation is cleaned up first.
{
  config = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
    home.activation.cmdKeyHappyConfig = lib.hm.dag.entryAfter ["linkGeneration"] ''
      target="$HOME/Library/Application Support/com.frobware.cmd-key-happy/config"
      run rm -f "$target"
      run ${pkgs.coreutils}/bin/install -Dm644 ${./d/cmd-key-happy/config} "$target"
    '';
  };
}
