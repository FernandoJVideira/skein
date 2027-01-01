.pragma library

// Skein's actions, used by the logo menu and by search. "menu" is the part of the logo menu that shows one,
// "ask" and "action" make it a question before it runs, and "needs" names a tool in Skein.tools.
function list(updateCommand) {
  return [
    { id: "about", menu: "top", text: "About this computer", glyph: "\uf05a", words: "system version information", command: "qs -c skein ipc call settings page system" },
    { id: "settings", menu: "top", text: "Settings…", glyph: "\uf013", words: "preferences", keys: "Super ,", command: "qs -c skein ipc call settings open" },
    { id: "update", menu: "top", text: "Software update", glyph: "\uf021", words: "upgrade packages", update: true, command: updateCommand },
    { id: "keybindings", menu: "top", text: "Keyboard shortcuts", glyph: "\uf11c", words: "key bindings hotkeys", keys: "Super K", group: true, command: "skein-exec skein-menu-keybindings" },
    { id: "capture", menu: "top", text: "Capture…", glyph: "\uf030", words: "screenshot recording text color", keys: "Super Ctrl C", command: "qs -c skein ipc call bar panel capture" },

    { id: "lock", menu: "session", text: "Lock screen", glyph: "\uf023", words: "", keys: "Super Ctrl L", group: true, command: "skein-exec skein-system-lock" },
    // hypridle, which locks before sleep, can be stopped
    { id: "sleep", menu: "session", text: "Sleep", glyph: "\uf186", words: "suspend", command: "skein-exec skein-system-lock && systemctl suspend" },
    { id: "logout", menu: "session", text: "Log out…", glyph: "\uf08b", words: "sign out quit session", ask: "Log out now?", action: "Log out", command: "skein-exec skein-system-logout" },
    { id: "restart", menu: "session", text: "Restart…", glyph: "\uf01e", words: "reboot", ask: "Restart now?", action: "Restart", command: "skein-exec skein-system-reboot" },
    { id: "shutdown", menu: "session", text: "Shut down…", glyph: "\uf011", words: "power off", ask: "Shut down now?", action: "Shut down", command: "skein-exec skein-system-shutdown" },

    { id: "screenshot", text: "Take screenshot", glyph: "\uf030", words: "capture print", command: "skein-exec skein-capture-screenshot" },
    { id: "record", text: "Record the screen", glyph: "\uf03d", words: "screen recording video capture", needs: "recorder", command: "skein-exec skein-menu screenrecord" },
    { id: "share", text: "Share…", glyph: "\uf1e0", words: "send localsend file", needs: "localsend", command: "skein-exec skein-menu share" },
    { id: "transcode", text: "Convert a picture or video…", glyph: "\uf0ec", words: "transcode resize", needs: "ffmpeg", command: "skein-exec skein-menu transcode" },
    { id: "reminder-set", text: "Set a reminder", glyph: "\uf017", words: "timer alarm", command: "skein-exec skein-menu reminder" },
    { id: "reminder-show", text: "Show reminders", glyph: "\uf017", words: "timer list", command: "skein-exec skein-reminder show" },
    { id: "reminder-clear", text: "Clear reminders", glyph: "\uf017", words: "timer cancel", command: "skein-exec skein-reminder clear" },
    { id: "power-menu", text: "Power menu", glyph: "\uf011", words: "system", command: "qs -c skein ipc call bar panel menu" },
    { id: "notification-dismiss", text: "Dismiss last notification", glyph: "\uf0f3", words: "close", command: "qs -c skein ipc call notifications dismiss" },
    { id: "notification-invoke", text: "Invoke last notification", glyph: "\uf0f3", words: "open", command: "qs -c skein ipc call notifications invokeLast" },
    { id: "notification-restore", text: "Restore last notification", glyph: "\uf0f3", words: "bring back", command: "qs -c skein ipc call notifications restoreLast" },
    { id: "weather-show", text: "Show weather", glyph: "\uf0c2", words: "forecast", command: "notify-send -u low \"$(skein-exec skein-weather-status)\"" },
    { id: "weather-toggle", text: "Toggle weather", glyph: "\uf0c2", words: "forecast hide", command: "skein-exec skein-toggle-weather-check" },
    { id: "zoom-reset", text: "Reset zoom", glyph: "\uf010", words: "magnifier", command: "hyprctl eval 'hl.config({ cursor = { zoom_factor = 1 } })'" },
    { id: "tmux-keys", text: "Tmux keys", glyph: "\uf120", words: "key bindings shortcuts terminal", needs: "tmux", command: "skein-exec skein-menu-tmux-keybindings" },
    { id: "wallpaper-next", text: "Next wallpaper", glyph: "\uf03e", words: "background", command: "skein-exec skein-theme-bg-next" },
    { id: "clipboard-clear", text: "Clear clipboard history", glyph: "\uf1f8", words: "forget copies", command: "skein-exec skein-clipboard clear" },
    // Search does this one itself
    { id: "forget", text: "Forget what I open often", glyph: "\uf1f8", words: "search history clear", command: "" }
  ];
}

// The user's own entries, from ~/.config/skein/menu-items: "Label<TAB>command" a line
function own(content) {
  const result = [];
  for (const line of content.split("\n")) {
    const match = line.match(/^\t*([^\t]+)\t+(.*?)\t*$/);
    if (match && match[2] !== "" && !match[1].startsWith("#")) {
      result.push({
        id: "own:" + match[1],
        text: match[1],
        command: match[2],
        group: result.length === 0
      });
    }
  }
  return result;
}
