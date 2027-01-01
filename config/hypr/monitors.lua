-- See https://wiki.hypr.land/Configuring/Basics/Monitors/
-- List current monitors and resolutions possible: hyprctl monitors all

-- The default is a straight 1x setup, right for low-resolution displays like 1080p, 1440p or ultrawides.
local skein_gdk_scale = 1
local skein_monitor_scale = 1

-- Optimized for retina-class 2x displays, like 13" 2.8K, 27" 5K, 32" 6K.
-- local skein_gdk_scale = 2
-- local skein_monitor_scale = "auto"

-- Good compromise for 27" or 32" 4K monitors (but fractional!): monitor scale 1.6, GDK scale 1.75.
-- local skein_gdk_scale = 1.75
-- local skein_monitor_scale = 1.6

hl.env("GDK_SCALE", tostring(skein_gdk_scale))
local catch_all = { output = "", mode = "preferred", position = "auto", scale = skein_monitor_scale }
hl.monitor(catch_all)

-- Positions and modes saved in Settings > Display.
-- BEGIN generated: monitors (skein-monitors-set)
local configured_positions = {}
-- END generated: monitors
-- BEGIN generated: modes (skein-monitors-set)
local configured_modes = {}
-- END generated: modes

-- Workspaces saved in Settings > Display. While there are none, each screen gets five of its own.
local saved_workspaces = false
do
  local hl = {
    workspace_rule = function(rule)
      saved_workspaces = true
      _G.hl.workspace_rule(rule)
    end,
  }
-- BEGIN generated: workspaces (skein-monitors-set)
-- END generated: workspaces
end

-- A screen keeps its five while it is unplugged. The numbering holds until the next reload, which
-- numbers the screens connected then.
local has_workspaces, screens = {}, 0
local function give_workspaces(name)
  if saved_workspaces or has_workspaces[name] then
    return
  end
  for i = 1, 5 do
    hl.workspace_rule({ workspace = tostring(screens * 5 + i), monitor = name, default = i == 1, persistent = true })
  end
  has_workspaces[name] = true
  screens = screens + 1
end

-- Your own rules for single screens, named by output as in "hyprctl monitors all": rotation, a fixed mode
-- or disabled. Each is a whole hl.monitor table, and it also holds when the screen is plugged in again.
local own_rules = {
-- Portrait/rotated secondary monitor (transform: 1 = 90°, 3 = 270°)
-- { output = "DP-2", mode = "preferred", position = "auto", scale = 1, transform = 1 },

-- Example for Framework 13 w/ 6K XDR Apple display.
-- { output = "DP-5", mode = "6016x3384@60", position = "auto", scale = 2 },
-- { output = "eDP-1", mode = "2880x1920@120", position = "auto", scale = 2 },

-- Disable the second ghost monitor on an Apple 6K XDR over Thunderbolt.
-- { output = "DP-2", disabled = true },
}

-- The highest refresh rate at the preferred resolution, which is the first mode a monitor lists.
-- The current size would not do: it stays at a lower one chosen earlier in Settings.
local function set_mode(mon, plugged_in)
  for _, rule in ipairs(own_rules) do
    if rule.output == mon.name then
      return
    end
  end

  local position = configured_positions[mon.name]
  local mode = configured_modes[mon.name]
  local preferred = mon.available_modes and mon.available_modes[1]
  local unchanged = false

  -- A fixed mode in the rule above, as in a virtual machine, is left alone
  if not mode and catch_all.mode == "preferred" and preferred then
    local best = preferred
    for _, m in ipairs(mon.available_modes) do
      if m.width == best.width and m.height == best.height and m.refresh_rate > best.refresh_rate then
        best = m
      end
    end
    local running = mon.width == best.width
      and mon.height == best.height
      and math.abs(mon.refresh_rate - best.refresh_rate) < 0.01
    -- A reload forgets this rule, so it is declared again even when the monitor already runs the mode
    if best.refresh_rate - preferred.refresh_rate > 0.01 then
      mode = string.format("%dx%d@%.2f", best.width, best.height, best.refresh_rate)
      unchanged = plugged_in and running and not position
    end
  end

  if (mode or position) and not unchanged then
    hl.monitor({
      output = mon.name,
      mode = mode or catch_all.mode,
      position = position or "auto",
      scale = skein_monitor_scale,
    })
  end
end

-- The laptop screen first, then the order in which they were connected
local function internal_first(a, b)
  local a_internal, b_internal = a.name:match("^eDP") ~= nil, b.name:match("^eDP") ~= nil
  if a_internal ~= b_internal then
    return a_internal
  end
  return (a.id or 0) < (b.id or 0)
end

local connected = {}
for _, mon in ipairs(hl.get_monitors()) do
  connected[#connected + 1] = mon
end
table.sort(connected, internal_first)
for _, mon in ipairs(connected) do
  set_mode(mon)
  give_workspaces(mon.name)
end
for _, rule in ipairs(own_rules) do
  hl.monitor(rule)
end

local xwayland_primary = (os.getenv("SKEIN_PATH") or (os.getenv("HOME") .. "/.local/share/skein"))
  .. "/libexec/skein-xwayland-primary"

hl.on("monitor.added", function(mon)
  set_mode(mon, true)
  give_workspaces(mon.name)
  hl.exec_cmd(xwayland_primary)
end)

hl.on("monitor.removed", function()
  hl.exec_cmd(xwayland_primary)
end)
