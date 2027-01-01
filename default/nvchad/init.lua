vim.g.base46_cache = vim.fn.stdpath "data" .. "/base46/"
vim.g.mapleader = " "

-- Called over RPC by libexec/skein-theme-set-nvchad
_G.SkeinReloadTheme = function()
  -- Lua caches the module, which would serve the old colours again
  package.loaded["themes.skein"] = nil
  require("nvchad.utils").reload()
end

local plugins = vim.fn.stdpath "data" .. "/lazy/"
local no_install = vim.env.SKEIN_NVIM_NO_INSTALL

local function no_network()
  if not no_install then
    vim.schedule(function()
      vim.notify(
        "Skein: Neovim's plugins need a network the first time. Start Neovim again when you are online.",
        vim.log.levels.WARN
      )
    end)
  end
end

local function git(...)
  local ok, job = pcall(vim.system, { "git", ... }, { env = { GIT_TERMINAL_PROMPT = "0" } })
  return ok and job:wait().code == 0
end

-- lazy.nvim and NvChad must be whole before lazy.setup. Cloned under another name first, so that an
-- interrupted download never gets the real one. `file` is one the whole plugin has
local function fetch(name, repo, file)
  local dir = plugins .. name
  if vim.uv.fs_stat(dir .. "/" .. file) and not vim.uv.fs_stat(dir .. ".cloning") then
    return true
  end
  if no_install then
    return false
  end
  local partial = dir .. ".partial"
  vim.fn.delete(partial, "rf")
  vim.fn.delete(dir, "rf")
  local ok, lock = pcall(function()
    return vim.json.decode(table.concat(vim.fn.readfile(vim.fn.stdpath "config" .. "/lazy-lock.json"), "\n"))
  end)
  local commit = ok and lock[name] and lock[name].commit
  vim.fn.mkdir(plugins, "p")
  if
    git("clone", "--filter=blob:none", "https://github.com/" .. repo .. ".git", partial)
    and (not commit or git("-C", partial, "checkout", "--quiet", commit))
    and vim.uv.fs_rename(partial, dir)
  then
    vim.fn.delete(dir .. ".cloning")
    return true
  end
  vim.fn.delete(partial, "rf")
  return false
end

if
  not fetch("lazy.nvim", "folke/lazy.nvim", "lua/lazy/init.lua")
  or not fetch("NvChad", "NvChad/NvChad", "lua/nvchad/plugins/init.lua")
then
  return no_network()
end

vim.opt.rtp:prepend(plugins .. "lazy.nvim")

local lazy_config = require "configs.lazy"

-- Or lazy.nvim drops a failed download from lazy-lock.json and then installs its newest commit
local has_lock, lock = pcall(require, "lazy.manage.lock")
if has_lock and lock.update then
  local write_lock = lock.update
  lock.update = function()
    local config = require "lazy.core.config"
    local ignored = config.spec.ignore_installed
    config.spec.ignore_installed = vim.deepcopy(ignored)
    for name, plugin in pairs(config.plugins) do
      if not plugin._.installed then
        config.spec.ignore_installed[name] = true
      end
    end
    write_lock()
    config.spec.ignore_installed = ignored
  end
end

-- NvChad's ui opens an old "NvChad News" popup over the first start unless this folder is there
vim.fn.mkdir(vim.fn.stdpath "data" .. "/nvnotify1", "p")

-- load plugins
require("lazy").setup({
  {
    "NvChad/NvChad",
    lazy = false,
    branch = "v2.5",
    import = "nvchad.plugins",
  },

  { import = "plugins" },
}, lazy_config)

-- The installer's window of a first start stays over the file. After a failure it says why, so it stays
local has_view, view = pcall(require, "lazy.view")
if has_view and view.visible and view.visible() then
  local failed = false
  for _, plugin in pairs(require("lazy.core.config").plugins) do
    failed = failed or not plugin._.installed or require("lazy.core.plugin").has_errors(plugin)
  end
  if not failed then
    -- Wiped with its window, it would leave lazy's diagnostics behind for a buffer that is gone
    vim.bo[view.view.buf].bufhidden = "hide"
    view.view:close()
  end
end

-- The network went away halfway: lazy.nvim tries these again at the next start
if not vim.uv.fs_stat(plugins .. "base46/lua") or not vim.uv.fs_stat(plugins .. "ui/lua") then
  return no_network()
end

-- load theme
if not vim.uv.fs_stat(vim.g.base46_cache .. "statusline") then
  require("base46").load_all_highlights()
end
dofile(vim.g.base46_cache .. "defaults")
dofile(vim.g.base46_cache .. "statusline")

require "options"
require "autocmds"

vim.schedule(function()
  require "mappings"
end)
