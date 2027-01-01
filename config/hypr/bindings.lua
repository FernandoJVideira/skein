-- Application bindings.
o.bind("SUPER + RETURN", "Terminal", { skein = "terminal" })
o.bind("SUPER + ALT + RETURN", "Tmux", { skein = "terminal-tmux" })
o.bind("SUPER + SHIFT + RETURN", "Browser", { skein = "browser" })
o.bind("SUPER + SHIFT + E", "File Explorer", { skein = "nautilus" })
o.bind("SUPER + ALT + SHIFT + E", "File Explorer (cwd)", { skein = "nautilus-cwd" })
o.bind("SUPER + SHIFT + B", "Browser", { skein = "browser" })
o.bind("SUPER + SHIFT + ALT + B", "Browser (private)", { skein = "browser --private" })
o.bind("SUPER + SHIFT + N", "Editor", { skein = "editor" })

-- Web app bindings.
o.bind("SUPER + SHIFT + M", "Google Maps", { webapp = "https://maps.google.com/", focus = true })
o.bind("SUPER + SHIFT + A", "ChatGPT", { webapp = "https://chatgpt.com" })
o.bind("SUPER + SHIFT + ALT + A", "Grok", { webapp = "https://grok.com" })
o.bind("SUPER + SHIFT + Y", "YouTube", { webapp = "https://youtube.com/" })

-- Add/overwrite extra bindings below.
hl.unbind("SUPER + L")
hl.unbind("SUPER + K")
hl.unbind("SUPER + J")
hl.unbind("SUPER + W")
hl.unbind("SUPER + T")
hl.unbind("SUPER + F")
hl.unbind("SUPER + SHIFT + F")
hl.unbind("SUPER + ALT + K")

-- While tmux, Neovim or Herdr runs in the foreground of a terminal, Super+H/J/K/L send it Ctrl+H/J/K/L
-- to move between its panes. Otherwise they move between windows.
local panes = require("default.hypr.panes")
local terminals = { kitty = true, Alacritty = true, foot = true, ["com.mitchellh.ghostty"] = true }
local function pane_or_window(key, direction)
  return function()
    local window = hl.get_active_window()
    if window and terminals[window.class] and panes.takes_keys(window.pid) then
      hl.dispatch(hl.dsp.send_shortcut({ mods = "CTRL", key = key }))
    else
      hl.dispatch(hl.dsp.focus({ direction = direction }))
    end
  end
end

o.bind("SUPER + H", "Focus on left window", pane_or_window("h", "l"))
o.bind("SUPER + L", "Focus on right window", pane_or_window("l", "r"))
o.bind("SUPER + K", "Focus on above window", pane_or_window("k", "u"))
o.bind("SUPER + J", "Focus on below window", pane_or_window("j", "d"))
o.bind("SUPER + SHIFT + H", "Swap window to the left", hl.dsp.window.swap({ direction = "l" }))
o.bind("SUPER + SHIFT + L", "Swap window to the right", hl.dsp.window.swap({ direction = "r" }))
o.bind("SUPER + SHIFT + K", "Swap window up", hl.dsp.window.swap({ direction = "u" }))
o.bind("SUPER + SHIFT + J", "Swap window down", hl.dsp.window.swap({ direction = "d" }))

o.bind("SUPER + Q", "Close window", o.libexec("skein-hyprland-window-killactive"))
o.bind("SUPER + CTRL + K", "Show key bindings", o.libexec("skein-menu-keybindings"))
o.bind(
  "SUPER + CTRL + ALT + K",
  "Show Tmux key bindings",
  o.libexec("skein-menu-tmux-keybindings")
)
o.bind("SUPER + V", "Toggle window split", hl.dsp.layout("togglesplit"))
o.bind("SUPER + F", "Toggle window floating/tiling", hl.dsp.window.float({ action = "toggle" }))
o.bind("SUPER + SHIFT + F", "Full screen", hl.dsp.window.fullscreen({ mode = "fullscreen" }))
o.bind(
  "SUPER + ALT + L",
  "Toggle workspace layout",
  o.libexec("skein-hyprland-workspace-layout-toggle")
)
