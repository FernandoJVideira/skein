-- What the Caps Lock key does, chosen in Settings > Input (default/hypr/toggles/caps-key-*.lua).
-- As a Super key it is Caps Lock again while a game has focus.
local M = { proc = "/proc" }

local forced = (os.getenv("XDG_RUNTIME_DIR") or "/tmp") .. "/skein-caps-forced"

local launcher_windows = {
  steam = true,
  steamwebhelper = true,
  lutris = true,
  ["net.lutris.lutris"] = true,
  heroic = true,
  ["com.heroicgameslauncher.hgl"] = true,
}
local game_parents = {
  reaper = true,
  ["lutris-wrapper"] = true,
  ["umu-run"] = true,
  heroic = true,
  gamescope = true,
  ["gamescope-wl"] = true,
}

-- Only the Caps Lock option changes; the others, such as grp:alts_toggle, stay
local function set_caps(option)
  local current = hl.get_config("input.kb_options") or ""
  local kept = {}
  for entry in current:gmatch("[^,%s]+") do
    if not entry:match("^caps:") and entry ~= "compose:caps" and entry ~= "[[EMPTY]]" then
      kept[#kept + 1] = entry
    end
  end
  kept[#kept + 1] = option
  local wanted = table.concat(kept, ",")
  if wanted ~= current then
    hl.config({ input = { kb_options = wanted } })
  end
end

local function process(pid, name)
  local file = io.open(M.proc .. "/" .. pid .. "/" .. name)
  if not file then
    return nil
  end
  local text = file:read("a")
  file:close()
  return text and (text:gsub("\n$", ""))
end
M.process = process

local function is_game(window)
  local class = (window and window.class or ""):lower()
  if class == "" or launcher_windows[class] then
    return false
  end
  if class:match("^steam_app_") or class:match("^gamescope") or class:match("%.exe$") then
    return true
  end

  local pid = window.pid
  if not pid or pid <= 1 then
    return false
  end
  local name = (process(pid, "comm") or ""):lower()
  if name == "gamescope" or name == "gamescope-wl" then
    return true
  end
  for _ = 1, 40 do
    pid = tonumber((process(pid, "stat") or ""):match(".*%) %S+ (%d+)"))
    if not pid or pid <= 1 then
      return false
    end
    name = process(pid, "comm")
    if not name then
      return false
    end
    if game_parents[name:lower()] then
      return true
    end
  end
  return false
end

local function is_forced()
  local file = io.open(forced)
  if file then
    file:close()
  end
  return file ~= nil
end

local function update()
  set_caps(not is_forced() and not is_game(hl.get_active_window()) and "caps:super" or nil)
end

local function toggle_forced()
  local message = "Caps Lock: Super key, except in games"
  if is_forced() then
    os.remove(forced)
  else
    local file = io.open(forced, "w")
    if file then
      file:close()
    end
    message = "Caps Lock is Caps Lock"
  end
  update()
  hl.exec_cmd(o.notify(message))
end

function M.use(choice)
  if choice ~= "super" then
    set_caps(choice == "compose" and "compose:caps" or nil)
    return
  end
  update()
  hl.on("window.active", update)
  o.bind("SUPER + CTRL + F12", "Toggle Caps Lock and Super", toggle_forced)
end

return M
