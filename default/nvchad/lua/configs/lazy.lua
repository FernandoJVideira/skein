return {
  defaults = { lazy = true },
  -- SKEIN_NVIM_NO_INSTALL: set by libexec/skein-theme-set-nvchad, which must not download
  install = { missing = not vim.env.SKEIN_NVIM_NO_INSTALL, colorscheme = { "nvchad" } },

  -- slow connections need more than the two minutes per plugin that are the default
  git = { timeout = 600 },

  ui = {
    icons = {
      ft = "",
      lazy = "󰂠 ",
      loaded = "",
      not_loaded = "",
    },
  },

  performance = {
    rtp = {
      disabled_plugins = {
        "2html_plugin",
        "tohtml",
        "getscript",
        "getscriptPlugin",
        "gzip",
        "logipat",
        "netrw",
        "netrwPlugin",
        "netrwSettings",
        "netrwFileHandlers",
        "matchit",
        "tar",
        "tarPlugin",
        "rrhelper",
        "spellfile_plugin",
        "vimball",
        "vimballPlugin",
        "zip",
        "zipPlugin",
        -- "tutor" is left enabled on purpose: it is the :Tutor command (see tutor/nvchad.tutor)
        "rplugin",
        "syntax",
        "synmenu",
        "optwin",
        "compiler",
        "bugreport",
        "ftplugin",
      },
    },
  },
}
