
-- Ported from d/ghostty.conf: alt+key sends ESC+key, for cmd-key-happy's
-- cmd/option swap. Disable with rex.altMetaKeys = false in rex.nix.
-- Ghostty lines 15-39 (no alt+r there either).
for c in ("abcdefghijklmnopqstuvwxyz"):gmatch(".") do
  rex.bind("alt+" .. c, "pane.send_key", { key = "alt+" .. c })
end
rex.bind("ctrl+i", "pane.send_key", { key = "tab" })               -- line 41: \t
rex.bind("alt+[", "pane.send_key", { key = "alt+shift+9" })        -- line 44: ESC ( (paredit)
rex.bind("alt+]", "pane.send_key", { key = "alt+shift+0" })        -- line 45: ESC ) (paredit)
rex.bind("alt+shift+x", "pane.send_key", { key = "alt+shift+1" })  -- line 54: ESC !
