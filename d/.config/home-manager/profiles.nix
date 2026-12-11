{ lib, ... }:

# Build profiles: how much of this configuration a machine gets.
#
#   core  — base shell: git, tmux, fzf, ripgrep, ... Enough to get a
#           recoverable environment up on a small or headless box.
#   dev   — core + programming languages (node, python, clojure, janet),
#           emacs and documentation tooling.
#   full  — dev + agents (llm-agents, datumctl, yolo, ...), cloud CLIs,
#           desktop packages, network diagnostics, jolt and una. The default,
#           and what `<user>@<system>` (no suffix) has always built.
#
# core ⊂ dev ⊂ full; modules gate their payload with lib.optionals / mkIf on
# config.dotfiles.profile. Packages that only belong to one tier live behind
# the matching gate in their module; configuration files that are harmless on
# every machine (rex, cmd-key-happy, ...) stay ungated.
{
  options.dotfiles.profile = lib.mkOption {
    type = lib.types.enum [ "core" "dev" "full" ];
    default = "full";
    description = "Which tier of the configuration to build (core ⊂ dev ⊂ full).";
  };
}
