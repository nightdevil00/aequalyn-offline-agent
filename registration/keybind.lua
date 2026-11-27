-- Append to ~/.config/hypr/aequalyn/user.lua (loaded last), then `hyprctl reload`.
-- Super+Shift+L = aequalyn-layout prev (taken); Super+A = select-all (taken);
-- Super+Shift+A is unbound.
hl.bind("SUPER + SHIFT + A", hl.dsp.exec_cmd("qs ipc call localLLM toggle"), { description = "Local LLM" })
