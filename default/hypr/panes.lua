-- Whether tmux, Neovim or Herdr is in the foreground of a terminal window, and so takes the pane keys.
local caps = require("default.hypr.caps")

local M = {}

local programs = { tmux = true, ["tmux: client"] = true, nvim = true, herdr = true }

local function add(list, pids)
  for pid in (pids or ""):gmatch("%d+") do
    list[#list + 1] = tonumber(pid)
  end
end

local function children(pid)
  return caps.process(pid, "task/" .. pid .. "/children")
end

-- Process group, controlling terminal and that terminal's foreground group
local function stat(pid)
  return (caps.process(pid, "stat") or ""):match(".*%) %S+ %S+ (%d+) %S+ (%d+) (%-?%d+)")
end

local function terminal_children(pid)
  local list = {}
  add(list, children(pid))
  for _, child in ipairs(list) do
    local _, tty = stat(child)
    if tty and tty ~= "0" then
      return list
    end
  end
  -- Ghostty starts its shells from another thread, and Lua cannot list the task folder
  local pipe = io.popen(string.format("cat '%s'/%d/task/*/children 2>/dev/null", caps.proc, pid))
  if pipe then
    add(list, pipe:read("a"))
    pipe:close()
  end
  return list
end

-- shortcut: one process with many windows (kitty --single-instance, Ghostty, foot server) matches a
-- program in any of them. Telling its windows apart needs the terminal's own remote control.
function M.takes_keys(pid)
  if not pid or pid <= 1 then
    return false
  end
  -- Everything below the shell too, as in Super+Alt+Return's "bash -c 'tmux attach || ...'"
  local queue = terminal_children(pid)
  local i = 1
  while i <= #queue and i <= 64 do
    local child = queue[i]
    local group, _, foreground = stat(child)
    if group and group == foreground then
      local name = (caps.process(child, "comm") or ""):gsub("^%.(.*)%-wrapped$", "%1")
      if programs[name] then
        return true
      end
    end
    add(queue, children(child))
    i = i + 1
  end
  return false
end

return M
