{ config, lib, ... }:

# Rex terminal multiplexer config (~/.config/rex/init.lua), migrated from
# tmux.conf. The Ghostty alt+key -> ESC+key bindings are an experiment kept in
# their own file: set rex.altMetaKeys = false to drop them.
let
  cfg = config.rex;
in
{
  options.rex.altMetaKeys = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = "Bind Ghostty's alt+key -> ESC+key keybinds in Rex via pane.send_key.";
  };

  config.home.file.".config/rex/init.lua".text =
    builtins.readFile ./d/rex/init.lua
    + lib.optionalString cfg.altMetaKeys (builtins.readFile ./d/rex/alt-meta.lua);
}
