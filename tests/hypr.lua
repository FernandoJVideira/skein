-- The Hyprland files of a new installation, loaded with a stand-in for hl. Run by "tests/check.sh hypr",
-- which gives it an empty HOME and XDG_RUNTIME_DIR.
local home, runtime = assert(os.getenv("HOME")), assert(os.getenv("XDG_RUNTIME_DIR"))
local root = assert(os.getenv("SKEIN_PATH"))
package.path = root .. "/?.lua;" .. package.path

local failed = false
local function check(what, got, wanted)
  if got ~= wanted then
    failed = true
    print(string.format("  %s: got %s, not %s", what, tostring(got), tostring(wanted)))
  end
end

local function write(path, text)
  local file = assert(io.open(path, "w"))
  file:write(text)
  file:close()
end

local function read(path)
  local file = assert(io.open(path))
  local text = file:read("a")
  file:close()
  return text
end

local function sh(command)
  check(command, (os.execute(command)), true)
end

-- Records what the configuration asks Hyprland for
local function hyprland(state)
  state = state or {}
  local w = { config = {}, binds = {}, handlers = {}, monitors = {}, workspaces = {}, done = {}, animations = {}, changes = 0 }
  w.window, w.screens = state.window, state.screens or {}

  local function dsp(name)
    return setmetatable({}, {
      __index = function(_, key)
        return dsp(name == "" and key or (name .. "." .. key))
      end,
      __call = function(_, arg)
        return { name = name, arg = arg }
      end,
    })
  end
  local function merge(prefix, values)
    for key, value in pairs(values) do
      if type(value) == "table" then
        merge(prefix .. key .. ".", value)
      else
        w.config[prefix .. key] = value
      end
    end
  end

  hl = {
    dsp = dsp(""),
    config = function(values)
      w.changes = w.changes + 1
      merge("", values)
    end,
    get_config = function(key)
      return w.config[key]
    end,
    bind = function(keys, dispatcher, options)
      w.binds[keys] = w.binds[keys] or {}
      table.insert(w.binds[keys], { run = dispatcher, description = options and options.description })
    end,
    unbind = function(keys)
      w.binds[keys] = nil
    end,
    on = function(event, handler)
      w.handlers[event] = w.handlers[event] or {}
      table.insert(w.handlers[event], handler)
    end,
    monitor = function(rule)
      table.insert(w.monitors, rule)
    end,
    workspace_rule = function(rule)
      local old = w.workspaces[rule.workspace]
      check("one screen for workspace " .. rule.workspace, old == nil or old.monitor == rule.monitor, true)
      w.workspaces[rule.workspace] = rule
    end,
    get_active_window = function()
      return w.window
    end,
    get_monitors = function()
      return w.screens
    end,
    dispatch = function(action)
      table.insert(w.done, action)
    end,
    exec_cmd = function(command)
      table.insert(w.done, command)
    end,
    env = function() end,
    curve = function() end,
    animation = function(rule)
      w.animations[rule.leaf] = rule
    end,
    window_rule = function() end,
  }

  function w.emit(event, ...)
    for _, handler in ipairs(w.handlers[event] or {}) do
      handler(...)
    end
  end

  -- The rule that ends up applying to a monitor
  function w.rule(name)
    for i = #w.monitors, 1, -1 do
      if w.monitors[i].output == name then
        return w.monitors[i]
      end
    end
  end

  package.loaded["default.hypr.glass_conf"] = nil
  package.loaded["default.hypr.caps"] = nil
  package.loaded["default.hypr.panes"] = nil
  o = nil
  require("default.hypr.helpers")
  package.loaded["default.hypr.helpers"] = nil
  return w
end

local function load_config(name)
  dofile(root .. "/config/hypr/" .. name .. ".lua")
end

-- Looks
local w = hyprland()
load_config("looknfeel")
check("gaps_in", w.config["general.gaps_in"], 8)
check("gaps_out", w.config["general.gaps_out"], 14)
check("border_size", w.config["general.border_size"], 1)
check("resize_on_border", w.config["general.resize_on_border"], true)
check("blur size", w.config["decoration.blur.size"], 4)
check("blur passes", w.config["decoration.blur.passes"], 3)
check("rounding", w.config["decoration.rounding"], nil)
sh('mkdir -p "$HOME/.config/skein"')
write(home .. "/.config/skein/glass.conf", "enabled=1\n")
w = hyprland()
load_config("looknfeel")
check("blur with glass", w.config["decoration.blur.size"], nil)
os.remove(home .. "/.config/skein/glass.conf")

-- Animation speeds: the shell's word, and your own animations after it
local function speeds(word, own)
  os.remove(home .. "/.local/state/skein/motion")
  if word then
    write(home .. "/.local/state/skein/motion", word .. "\n")
  end
  local w = hyprland()
  dofile(root .. "/default/hypr/looknfeel.lua")
  if own then
    assert(load(own))()
  end
  return w.animations.border.speed, w.animations.windows.speed
end
sh('mkdir -p "$HOME/.local/state/skein"')
-- Never the state folder of whoever runs this
require("default.hypr.paths").state_home = home .. "/.local/state"
for _, case in ipairs({
  { "off", 1.2, 2 },
  { "fast", 0.72, 1.2 },
  { "normal", 1.2, 2 },
  { "slow", 1.8, 3 },
  { "sideways", 1.2, 2 },
  { false, 1.2, 2 },
}) do
  local fast, normal = speeds(case[1] or nil)
  check("fast speed for " .. tostring(case[1]), fast, case[2])
  check("normal speed for " .. tostring(case[1]), normal, case[3])
end
local _, mine = speeds("slow", 'hl.animation({ leaf = "windows", speed = 7 })')
check("your own animation wins", mine, 7)
os.remove(home .. "/.local/state/skein/motion")

-- Pane keys, with a made-up /proc
local function fake(pid, name, group, foreground, children, thread)
  local tasks = string.format("%s/proc/%d/task/%d", home, pid, thread or pid)
  sh('mkdir -p "' .. tasks .. '"')
  write(home .. "/proc/" .. pid .. "/comm", name .. "\n")
  local tty = foreground > 0 and 34816 or 0
  local stat = "%d (%s) S 1 %d %d %d %d\n"
  write(home .. "/proc/" .. pid .. "/stat", string.format(stat, pid, name, group, group, tty, foreground))
  write(tasks .. "/children", children or "")
end
-- A terminal whose shell runs the given foreground program
local function terminal(pid, name)
  fake(pid, "term", pid, -1, pid + 1 .. " ")
  fake(pid + 1, "zsh", pid + 1, pid + 2, pid + 2 .. " ")
  fake(pid + 2, name, pid + 2, pid + 2)
end
for pid, name in pairs({ [100] = "tmux: client", [110] = "nvim", [120] = ".nvim-wrapped", [130] = "herdr", [140] = "less" }) do
  terminal(pid, name)
end
fake(200, "term", 200, -1, "201 ")
fake(201, "zsh", 201, 201)
-- A suspended editor: the shell has the terminal again
fake(210, "term", 210, -1, "211 ")
fake(211, "zsh", 211, 211, "212 ")
fake(212, "nvim", 212, 211)
-- tmux below the bash of Super+Alt+Return, in its process group
fake(220, "term", 220, -1, "221 ")
fake(221, "bash", 221, 221, "222 ")
fake(222, "tmux: client", 221, 221)
-- Ghostty's shells belong to another of its threads
fake(230, "ghostty", 230, -1, "231 ", 299)
fake(231, "nvim", 231, 231)
sh('mkdir -p "' .. home .. '/proc/230/task/230"')
write(home .. "/proc/230/task/230/children", "")

w = hyprland()
require("default.hypr.caps").proc = home .. "/proc"
load_config("bindings")
for key, direction in pairs({ H = "l", J = "d", K = "u", L = "r" }) do
  local binds = w.binds["SUPER + " .. key]
  check("one action on " .. key, #binds, 1)
  check("description of " .. key, binds[1].description:match("^Focus on ") ~= nil, true)
  local function press(class, pid)
    w.window, w.done = { class = class, pid = pid }, {}
    binds[1].run()
    local action = w.done[1]
    return action.name == "focus" and "focus " .. action.arg.direction or action.arg.mods .. "+" .. action.arg.key
  end
  local keys, moves = "CTRL+" .. key:lower(), "focus " .. direction
  for _, class in ipairs({ "kitty", "Alacritty", "foot", "com.mitchellh.ghostty" }) do
    check(key .. " with Neovim in " .. class, press(class, 110), keys)
    check(key .. " in a plain " .. class, press(class, 200), moves)
  end
  check(key .. " outside a terminal", press("firefox", 110), moves)
  check(key .. " with tmux", press("kitty", 100), keys)
  check(key .. " with wrapped Neovim", press("kitty", 120), keys)
  check(key .. " with Herdr", press("kitty", 130), keys)
  check(key .. " with another program", press("kitty", 140), moves)
  check(key .. " with a suspended Neovim", press("kitty", 210), moves)
  check(key .. " with tmux below bash", press("kitty", 220), keys)
  check(key .. " from another thread", press("com.mitchellh.ghostty", 230), keys)
  check(key .. " with no /proc entry", press("kitty", 999), moves)
  check(key .. " with no pid", press("kitty", nil), moves)
end

-- Screens
local function mode(width, height, rate)
  return { width = width, height = height, refresh_rate = rate }
end
local function screen(id, name, modes, running)
  running = running or modes[1]
  return {
    id = id,
    name = name,
    width = running.width,
    height = running.height,
    refresh_rate = running.refresh_rate,
    available_modes = modes,
  }
end
local function workspaces_of(w, name)
  local list = {}
  for i = 1, 30 do
    local rule = w.workspaces[tostring(i)]
    if rule and rule.monitor == name then
      table.insert(list, i)
    end
  end
  return table.concat(list, ",")
end

local plain = screen(0, "DP-1", { mode(1920, 1080, 60.0) })
local fast = screen(0, "DP-1", { mode(2560, 1440, 59.95), mode(2560, 1440, 144.0), mode(1920, 1080, 240.0) })

w = hyprland({ screens = { plain } })
load_config("monitors")
check("60 Hz screen left to preferred", w.rule("DP-1"), nil)
check("catch-all", w.monitors[1].mode, "preferred")
check("one screen's workspaces", workspaces_of(w, "DP-1"), "1,2,3,4,5")
check("first is default", w.workspaces["1"].default, true)
check("persistent", w.workspaces["5"].persistent, true)

w = hyprland({ screens = { fast } })
load_config("monitors")
check("144 Hz", w.rule("DP-1").mode, "2560x1440@144.00")

-- A reload while it runs the mode declares the same rule, or the catch-all would take over
w = hyprland({ screens = { screen(0, "DP-1", fast.available_modes, mode(2560, 1440, 143.998)) } })
load_config("monitors")
check("144 Hz after a reload", w.rule("DP-1").mode, "2560x1440@144.00")

-- A lower resolution chosen earlier does not stick
w = hyprland({ screens = { screen(0, "DP-1", fast.available_modes, mode(1920, 1080, 240.0)) } })
load_config("monitors")
check("preferred resolution again", w.rule("DP-1").mode, "2560x1440@144.00")

w = hyprland({ screens = { screen(0, "HDMI-A-1", { mode(3840, 2160, 60.0), mode(4096, 2160, 60.0), mode(3840, 2160, 120.0) }) } })
load_config("monitors")
check("4K TV", w.rule("HDMI-A-1").mode, "3840x2160@120.00")

w = hyprland({ screens = { screen(1, "HDMI-A-1", plain.available_modes), screen(0, "eDP-1", plain.available_modes) } })
load_config("monitors")
check("laptop screen", workspaces_of(w, "eDP-1"), "1,2,3,4,5")
check("external screen", workspaces_of(w, "HDMI-A-1"), "6,7,8,9,10")

w = hyprland()
load_config("monitors")
check("no workspaces without screens", next(w.workspaces), nil)
w.emit("monitor.added", fast)
w.emit("monitor.added", screen(1, "HDMI-A-1", plain.available_modes))
w.emit("monitor.removed")
w.emit("monitor.added", screen(1, "HDMI-A-1", plain.available_modes))
check("mode of a screen added later", w.rule("DP-1").mode, "2560x1440@144.00")
check("its workspaces", workspaces_of(w, "DP-1"), "1,2,3,4,5")
check("replugged screen", workspaces_of(w, "HDMI-A-1"), "6,7,8,9,10")
check("X primary", #w.done, 4)
local rules = #w.monitors
w.emit("monitor.added", screen(0, "DP-1", fast.available_modes, mode(2560, 1440, 143.998)))
check("already running the mode", #w.monitors, rules)

-- Saved position, plugged in while running the best mode: preferred would drop the refresh rate
local monitors_lua = read(root .. "/config/hypr/monitors.lua")
w = hyprland()
assert(load((monitors_lua:gsub("local configured_positions = {}", 'local configured_positions = { ["DP-1"] = "0x0" }'))))()
w.emit("monitor.added", screen(0, "DP-1", fast.available_modes, mode(2560, 1440, 143.998)))
check("best mode kept", w.rule("DP-1").mode, "2560x1440@144.00")
check("at the saved position", w.rule("DP-1").position, "0x0")

-- A screen with its own rule keeps it
local mine = '{ output = "DP-1", mode = "preferred", position = "auto", scale = 1, transform = 1 },'
w = hyprland()
assert(load((monitors_lua:gsub("local own_rules = {\n", "%0" .. mine .. "\n"))))()
w.emit("monitor.added", fast)
check("own rule when plugged in", w.rule("DP-1").transform, 1)
check("its workspaces with its own rule", workspaces_of(w, "DP-1"), "1,2,3,4,5")
w = hyprland({ screens = { fast } })
assert(load((monitors_lua:gsub("local own_rules = {\n", "%0" .. mine .. "\n"))))()
check("own rule at load", w.rule("DP-1").transform, 1)

-- A virtual machine: SkeinOS writes a fixed mode into the catch-all
local _, count = monitors_lua:gsub("\n%-%-[^\n]*", ""):gsub('mode = "preferred"', "")
check('mode = "preferred" appears once in active code', count, 1)
w = hyprland({ screens = { fast } })
assert(load((monitors_lua:gsub('mode = "preferred"', 'mode = "1920x1080@60"'))))()
check("fixed mode kept", w.rule("DP-1"), nil)

-- Settings > Display writes into this file and into one with the older variable and no modes block
local work = home .. "/monitors"
sh('mkdir -p "' .. work .. '/bin"')
write(work .. "/bin/hyprctl", [[
#!/bin/sh
[ "$1" != monitors ] || cat "$(dirname "$0")/monitors.json"
]])
write(work .. "/bin/xrandr", "#!/bin/sh\nexit 0\n")
sh('chmod +x "' .. work .. '"/bin/*')
write(work .. "/bin/monitors.json", [[
[{"name": "DP-1", "x": 0, "y": 0, "width": 2560, "height": 1440, "refreshRate": 143.998, "scale": 1,
  "disabled": false, "availableModes": ["2560x1440@59.95Hz", "2560x1440@144.00Hz"]},
 {"name": "HDMI-A-1", "x": 2560, "y": 0, "width": 1920, "height": 1080, "refreshRate": 60, "scale": 1,
  "disabled": false, "availableModes": ["1920x1080@60.00Hz"]}]
]])

local older = [[
local omarchy_monitor_scale = 1
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = omarchy_monitor_scale })
-- BEGIN generated: monitors (lib/monitors.sh)
local configured_positions = {}
-- END generated: monitors
local function pin_monitor(selector)
  local mon = selector
  local position = configured_positions[mon.name]
  if not position then return end
  local best = nil
  for _, m in ipairs(mon.available_modes) do best = best or m end
  hl.monitor({ output = mon.name, mode = "best", position = position, scale = omarchy_monitor_scale })
end
for _, mon in ipairs(hl.get_monitors()) do pin_monitor(mon) end
-- BEGIN generated: workspaces (lib/monitors.sh)
-- END generated: workspaces
]]

for label, text in pairs({ skein = monitors_lua, older = older }) do
  local file = work .. "/" .. label .. ".lua"
  write(file, text)
  local function set(args)
    sh(
      string.format(
        'PATH="%s/bin:$PATH" SKEIN_MONITORS_LUA="%s" SKEIN_NO_RELOAD=1 bash "%s/libexec/skein-monitors-set" %s',
        work,
        file,
        root,
        args
      )
    )
  end
  set("main HDMI-A-1")
  set("layout DP-1=0x0 HDMI-A-1=2560x0")
  set("save DP-1 2560x1440@59.95")
  w = hyprland({ screens = { fast, screen(1, "HDMI-A-1", plain.available_modes) } })
  dofile(file)
  check(label .. ": saved mode", w.rule("DP-1").mode, "2560x1440@59.95")
  check(label .. ": saved position", w.rule("HDMI-A-1").position, "2560x0")
  check(label .. ": scale", w.rule("DP-1").scale, 1)
  check(label .. ": main screen's workspaces", workspaces_of(w, "HDMI-A-1"), "1,2,3,4,5")
  check(label .. ": other screen's workspaces", workspaces_of(w, "DP-1"), "6,7,8,9,10")
end

-- Caps Lock
local function caps(choice, options, window)
  local w = hyprland({ window = window })
  require("default.hypr.caps").proc = home .. "/proc"
  hl.config({ input = { kb_options = options } })
  dofile(root .. "/default/hypr/toggles/caps-key-" .. choice .. ".lua")
  function w.focus(window)
    w.window = window
    w.emit("window.active", window)
    return w.config["input.kb_options"]
  end
  return w
end
local function options(w)
  return w.config["input.kb_options"]
end

check("normal Caps Lock", options(caps("caps", "compose:caps")), "")
check("Compose key", options(caps("compose", "")), "compose:caps")
check("layout switch kept", options(caps("compose", "grp:alts_toggle,caps:escape")), "grp:alts_toggle,compose:caps")
check("layout switch alone", options(caps("caps", "grp:alts_toggle,compose:caps")), "grp:alts_toggle")
check("no handler without Super", next(caps("caps", "").handlers), nil)

local function process(pid, name, parent)
  sh(string.format('mkdir -p "%s/proc/%d"', home, pid))
  write(home .. "/proc/" .. pid .. "/comm", name .. "\n")
  write(home .. "/proc/" .. pid .. "/stat", string.format("%d (%s) S %d 1 1\n", pid, name, parent))
end
process(10, "reaper", 1)
process(20, "some (odd) name", 10)
process(30, "game", 20)
process(40, "kitty", 1)

w = caps("super", "grp:alts_toggle,compose:caps", { class = "kitty", pid = 40 })
check("Super key", options(w), "grp:alts_toggle,caps:super")
check("game by class", w.focus({ class = "steam_app_123", pid = 40 }), "grp:alts_toggle")
check("game lost focus", w.focus({ class = "kitty", pid = 40 }), "grp:alts_toggle,caps:super")
check("Windows program", w.focus({ class = "Game.EXE", pid = 40 }), "grp:alts_toggle")
check("no window", w.focus(nil), "grp:alts_toggle,caps:super")
check("game by parent", w.focus({ class = "something", pid = 30 }), "grp:alts_toggle")
check("launcher window", w.focus({ class = "steam", pid = 30 }), "grp:alts_toggle,caps:super")
local changes = w.changes
w.focus({ class = "firefox", pid = 40 })
check("unchanged option not set again", w.changes, changes)

local force = w.binds["SUPER + CTRL + F12"][1].run
force()
check("forced", options(w), "grp:alts_toggle")
check("forced stays", w.focus({ class = "kitty", pid = 40 }), "grp:alts_toggle")
force()
check("forced off", options(w), "grp:alts_toggle,caps:super")
check("notifications", #w.done, 2)
force()
check("forced survives a reload", options(caps("super", "", { class = "kitty", pid = 40 })), "")
os.remove(runtime .. "/skein-caps-forced")
check("reload during a game", options(caps("super", "", { class = "gamescope", pid = 40 })), "")

-- Choosing, and what Settings reads
local state = home .. "/.local/state/skein/toggles/hypr"
write(work .. "/bin/hyprctl", [[
#!/bin/sh
case "$1" in
getoption) [ -n "$OPTIONS" ] && printf '{"str": "%s"}\n' "$OPTIONS" ;;
reload) echo reload >>"$HOME/reloads" ;;
*) exit 1 ;;
esac
]])
local function run(args, env)
  local command = string.format('%s PATH="%s/bin:$PATH" bash "%s/libexec/skein-caps-key" %s', env or "", work, root, args or "")
  local pipe = assert(io.popen(command))
  local out = pipe:read("a"):gsub("\n$", "")
  pipe:close()
  return out
end
check("existing user", run("", "OPTIONS=compose:caps"), "compose")
check("own Super", run("", "OPTIONS=grp:alts_toggle,caps:super"), "super")
check("normal", run("", "OPTIONS=grp:alts_toggle"), "caps")
check("no hyprctl answer", run(), "")
write(runtime .. "/skein-caps-forced", "")
for _, choice in ipairs({ "super", "compose", "caps" }) do
  run(choice)
  check("choice " .. choice, run("", "OPTIONS=compose:caps"), choice)
  local pipe = assert(io.popen('ls "' .. state .. '"'))
  check("one file for " .. choice, pipe:read("a"), "caps-key-" .. choice .. ".lua\n")
  pipe:close()
end
check("one reload each", read(home .. "/reloads"), "reload\nreload\nreload\n")
check("force cleared", io.open(runtime .. "/skein-caps-forced"), nil)
sh(string.format('PATH="%s/bin:$PATH" bash "%s/libexec/skein-settings-state" | jq -e \'.capsKey == "caps"\' >/dev/null', work, root))
sh('rm "' .. state .. '"/caps-key-*.lua')
sh(string.format('PATH="%s/bin:$PATH" bash "%s/libexec/skein-settings-state" | jq -e \'.capsKey == ""\' >/dev/null', work, root))

-- Shortcuts, on a new computer and on one set up before search could find them
local function shortcuts(first)
  local w = hyprland()
  local own = first .. read(root .. "/config/hypr/bindings.lua") .. 'hl.unbind("SUPER + CTRL + R")\n'
  for _, name in ipairs({ "media", "tiling", "utilities", "extra" }) do
    package.loaded["default.hypr.bindings." .. name] = nil
  end
  for _, name in ipairs({ "media", "tiling", "utilities" }) do
    require("default.hypr.bindings." .. name)
  end
  assert(load(own))()
  for keys, binds in pairs(w.binds) do
    -- Alt+Tab focuses and raises, with a binding for each
    if not keys:match("^ALT .*TAB$") then
      check("one action on " .. keys, #binds, 1)
    end
  end
  return w
end
local moved = {
  "SUPER + SHIFT + CTRL + COMMA",
  "SUPER + ALT + COMMA",
  "SUPER + SHIFT + ALT + COMMA",
  "SUPER + CTRL + ALT + R",
  "SUPER + SHIFT + CTRL + R",
  "SUPER + SHIFT + W",
  "SUPER + CTRL + ALT + W",
  "SUPER + CTRL + ALT + Z",
}
local new = shortcuts("")
local zoom = {}
for _ = 1, 5 do
  new.binds["SUPER + CTRL + Z"][1].run()
  table.insert(zoom, math.floor(new.config["cursor.zoom_factor"]))
end
check("zoom goes back after 4x", table.concat(zoom, ","), "2,3,4,1,2")
local old = shortcuts('require("default.hypr.bindings.extra")\n')
for _, keys in ipairs(moved) do
  check("new computer, " .. keys, new.binds[keys], nil)
  check("existing computer, " .. keys, old.binds[keys] ~= nil, true)
end
check("existing computer, own unbind wins", old.binds["SUPER + CTRL + R"], nil)
check("no web apps for new computers", new.binds["SUPER + SHIFT + A"], nil)
-- The migration that keeps those shortcuts, with stand-ins
local dir = home .. "/migration"
sh('mkdir -p "' .. dir .. '/bin" "' .. dir .. '/skein/libexec"')
for name, text in pairs({
  ["bin/sudo"] = '#!/bin/sh\necho "$*" >>"$HOME/sudo"\nexit 1\n',
  ["bin/dnf"] = "#!/bin/sh\n",
  ["bin/pacman"] = "#!/bin/sh\n",
  ["skein/libexec/skein-refresh-bar"] = '#!/bin/sh\necho bar >>"$HOME/bar"\n',
}) do
  write(dir .. "/" .. name, text)
  sh('chmod +x "' .. dir .. "/" .. name .. '"')
end
local line = 'require("default.hypr.bindings.extra")\n'
for _, case in ipairs({ "file", "link", "missing" }) do
  local mine = dir .. "/" .. case
  local file = mine .. "/.config/hypr/bindings.lua"
  sh('mkdir -p "' .. mine .. '/.config/hypr"')
  if case == "link" then
    write(mine .. "/managed", "-- mine\n\n")
    sh('ln -s "' .. mine .. '/managed" "' .. file .. '"')
  elseif case == "file" then
    write(file, "-- mine\n\n")
  end
  for _ = 1, 2 do
    sh(
      string.format(
        'HOME="%s" PATH="%s/bin:$PATH" SKEIN_PATH="%s/skein" bash "%s/migrations/1799200000.sh" 2>/dev/null',
        mine,
        dir,
        dir,
        root
      )
    )
  end
  check("bar refreshed, " .. case, read(mine .. "/bar"), "bar\nbar\n")
  if case == "missing" then
    check("a missing file stays missing", io.open(file), nil)
  else
    check("the line is added once, " .. case, read(file), line .. "-- mine\n\n")
  end
  if case == "link" then
    sh('test -L "' .. file .. '"')
  end
  if case ~= "missing" then
    -- One backup after two runs, with the file as it was
    sh('[ "$(ls "' .. file .. '".bak.* | wc -l)" -eq 1 ] && printf -- "-- mine\\n\\n" | cmp -s - "' .. file .. '".bak.*')
  end
end

-- Without a backup the file is left as it is
local mine = dir .. "/nobackup"
local file = mine .. "/.config/hypr/bindings.lua"
sh('mkdir -p "' .. mine .. '/.config/hypr" "' .. mine .. '/bin"')
write(file, "-- mine\n")
write(mine .. "/bin/cp", "#!/bin/sh\nexit 1\n")
sh('chmod +x "' .. mine .. '/bin/cp"')
sh(
  string.format(
    'HOME="%s" PATH="%s/bin:%s/bin:$PATH" SKEIN_PATH="%s/skein" bash "%s/migrations/1799200000.sh" 2>"%s/errors"',
    mine,
    mine,
    dir,
    dir,
    root,
    mine
  )
)
check("not touched without a backup", read(file), "-- mine\n")
check("and it says so", read(mine .. "/errors"):match("could not be backed up") ~= nil, true)

os.exit(not failed)
