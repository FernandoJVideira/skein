require("nvchad.configs.lspconfig").defaults()

local function found(program)
  return vim.fn.executable(program) == 1
end

-- NvChad enables lua_ls, and Neovim complains about a server whose program is missing
if not found "lua-language-server" then
  vim.lsp.enable("lua_ls", false)
end

-- Language servers, and the formatters conform uses (configs/conform.lua). Mason installs the ones that are
-- not on the computer, in the background, the first time a file is opened. `needs`: any one of these must be
-- here for Mason to install it
local tools = {
  { "gopls", program = "gopls", needs = { "go" }, server = "gopls" },
  { "goimports", program = "goimports", needs = { "go" } },
  { "vtsls", program = "vtsls", needs = { "npm" }, server = "vtsls" },
  { "vue-language-server", program = "vue-language-server", needs = { "npm" }, server = "vue_ls" },
  { "html-lsp", program = "vscode-html-language-server", needs = { "npm" }, server = "html" },
  { "css-lsp", program = "vscode-css-language-server", needs = { "npm" }, server = "cssls" },
  { "prettier", program = "prettier", needs = { "npm" } },
  { "stylua", program = "stylua", needs = { "go", "npm" } },
}

-- Go
vim.lsp.config("gopls", {
  settings = {
    gopls = {
      gofumpt = true,
      usePlaceholders = true, -- complete a call with its parameters as placeholders
      completeUnimported = true, -- complete packages that are not imported yet, and add the import
      staticcheck = true,
      analyses = { unusedparams = true, unusedwrite = true, nilness = true },
    },
  },
})

-- TypeScript and JavaScript; also the TypeScript inside .vue files, through Vue's tsserver plugin.
-- vue_ls (Vue 3, "hybrid mode") only handles the template and styles of a .vue file and asks vtsls for the
-- rest; its forwarding is in nvim-lspconfig's own lsp/vue_ls.lua.
local function vue_location()
  local mason = vim.fn.stdpath "data" .. "/mason/packages/vue-language-server/node_modules/@vue/language-server"
  if vim.uv.fs_stat(mason) then
    return mason
  end
  -- installed on the computer: its program is a file inside the package
  local program = vim.uv.fs_realpath(vim.fn.exepath "vue-language-server") or ""
  return program:match "^(.*/@vue/language%-server)/" or mason
end

local vue_plugin = {
  name = "@vue/typescript-plugin",
  location = vue_location(),
  languages = { "vue" },
  configNamespace = "typescript",
}
vim.lsp.config("vtsls", {
  filetypes = { "javascript", "javascriptreact", "typescript", "typescriptreact", "vue" },
  settings = {
    vtsls = { tsserver = { globalPlugins = { vue_plugin } } },
  },
})

-- Enables the servers whose program is here. Called again after Mason installs one
local function enable_servers()
  local servers = {}
  for _, tool in ipairs(tools) do
    -- vue_ls asks vtsls for the TypeScript and reports an error without it
    if tool.server and found(tool.program) and (tool.server ~= "vue_ls" or found "vtsls") then
      table.insert(servers, tool.server)
    end
  end
  if #servers == 0 then
    return
  end
  vim.lsp.enable(servers)

  -- This file loads after the first buffer was opened (NvChad loads lspconfig on its FilePost event), and
  -- that buffer's FileType event, which is what attaches a server, has already gone by: fire it again
  vim.schedule(function()
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
      if vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].buftype == "" and vim.bo[buf].filetype ~= "" then
        vim.api.nvim_exec_autocmds("FileType", { group = "nvim.lsp.enable", buffer = buf })
      end
    end
  end)
end

local function install_missing()
  local missing = vim.tbl_filter(function(tool)
    return not found(tool.program) and vim.iter(tool.needs):any(found)
  end, tools)
  local ok, registry = pcall(require, "mason-registry")
  if #missing == 0 or not ok then
    return
  end
  registry.refresh(function()
    for _, tool in ipairs(missing) do
      local known, package = pcall(registry.get_package, tool[1])
      if known and not package:is_installed() and not package:is_installing() then
        vim.notify("Mason: installing " .. tool[1])
        package:install(nil, vim.schedule_wrap(enable_servers))
      end
    end
  end)
end

enable_servers()
vim.schedule(install_missing)

-- read :h vim.lsp.config for changing options of lsp servers
