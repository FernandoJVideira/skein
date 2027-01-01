-- Shortcuts for computers set up before search could find these. New ones do not load this file:
-- to get them back, add require("default.hypr.bindings.extra") to ~/.config/hypr/bindings.lua.
o.bind("SUPER + SHIFT + CTRL + COMMA", "Dismiss last notification", "qs -c skein ipc call notifications dismiss")
o.bind("SUPER + ALT + COMMA", "Invoke last notification", "qs -c skein ipc call notifications invokeLast")
o.bind("SUPER + SHIFT + ALT + COMMA", "Restore last notification", "qs -c skein ipc call notifications restoreLast")
o.bind("SUPER + SHIFT + W", "Toggle weather", o.libexec("skein-toggle-weather-check"))
o.bind("SUPER + CTRL + R", "Set reminder", o.libexec("skein-menu reminder-set"))
o.bind("SUPER + CTRL + ALT + R", "Show reminders", o.libexec("skein-reminder show"))
o.bind("SUPER + SHIFT + CTRL + R", "Clear reminders", o.libexec("skein-reminder clear"))
o.bind(
  "SUPER + CTRL + ALT + W",
  "Show weather",
  'notify-send -u low "$(' .. o.libexec("skein-weather-status") .. ')"'
)
o.bind("SUPER + CTRL + ALT + Z", "Reset zoom", function()
  hl.config({ cursor = { zoom_factor = 1 } })
end)
