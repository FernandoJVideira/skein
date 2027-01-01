-- skein:nvchad-theme-loader (libexec/skein-theme-set-nvchad looks for this line)
-- The NvChad theme "skein": the colours of the current desktop theme.
local function set(name)
  local value = vim.env[name]
  return value ~= "" and value or nil
end

local skein = set "SKEIN_CONFIG_HOME" or (set "XDG_CONFIG_HOME" or vim.env.HOME .. "/.config") .. "/skein"

local ok, theme = pcall(dofile, skein .. "/current/theme/nvchad-theme.lua")
if ok and type(theme) == "table" and theme.base_30 and theme.base_16 then
  return theme
end

return require "base46.themes.onedark"
