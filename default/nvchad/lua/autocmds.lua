require "nvchad.autocmds"

-- Open the file tree at startup, with the cursor staying in the editor. Skipped for
-- headless runs, diffs and git's commit/rebase editors.
vim.api.nvim_create_autocmd("VimEnter", {
  callback = function()
    if #vim.api.nvim_list_uis() == 0 or vim.o.diff then
      return
    end
    if vim.tbl_contains({ "gitcommit", "gitrebase" }, vim.bo.filetype) then
      return
    end
    local api = require "nvim-tree.api"
    if not api.tree.is_visible() then
      api.tree.toggle { focus = false, find_file = true }
    end
  end,
})

-- :q in the last real window also closes the file tree, so Neovim exits instead of
-- stranding you in a lone tree window.
vim.api.nvim_create_autocmd("QuitPre", {
  callback = function()
    local wins = vim.api.nvim_list_wins()
    local tree_wins, floating = {}, 0
    for _, w in ipairs(wins) do
      local name = vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(w))
      if name:match "NvimTree_" then
        table.insert(tree_wins, w)
      elseif vim.api.nvim_win_get_config(w).relative ~= "" then
        floating = floating + 1
      end
    end
    if #tree_wins > 0 and #wins - floating - #tree_wins == 1 then
      for _, w in ipairs(tree_wins) do
        vim.api.nvim_win_close(w, true)
      end
    end
  end,
})

-- Files changed by another program: reload them (unless they have unsaved edits here).
-- A timer, because CursorHold only fires after a keypress and Neovim is often idle meanwhile.
vim.o.autoread = true
local function reload_changed_files()
  if vim.fn.mode() ~= "c" then
    vim.cmd "silent! checktime"
  end
end
vim.api.nvim_create_autocmd({ "FocusGained", "BufEnter", "TermLeave" }, { callback = reload_changed_files })
vim.uv.new_timer():start(1000, 1000, vim.schedule_wrap(reload_changed_files))

-- Format on save is set up in configs/conform.lua; this turns it off and on for the session
vim.api.nvim_create_user_command("FormatToggle", function()
  vim.g.disable_autoformat = not vim.g.disable_autoformat
  vim.notify("Format on save: " .. (vim.g.disable_autoformat and "off" or "on"))
end, { desc = "Toggle format on save" })
