#!/usr/bin/env bash

# The part of tests/check.sh for Neovim and the tmux key list, on throwaway homes with stand-ins:
# what the installer and a theme switch leave alone, what every theme renders, what Mason is asked for,
# and the first start without a network, in a real Neovim.

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
failed=0
fail() { echo "  $*" >&2; failed=1; }
unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME XDG_CACHE_HOME XDG_RUNTIME_DIR NVIM_APPNAME SKEIN_CONFIG_HOME SKEIN_ROOT SKEIN_PATH

bin="$work/bin"
mkdir -p "$bin"
for cmd in sudo gsettings skein-exec pipx mise; do
  printf '#!/bin/sh\n' >"$bin/$cmd"
done
chmod +x "$bin"/*

new_home() { # <name>, sets $home
  home="$work/$1"
  mkdir -p "$home/.local/share" "$home/.config"
  ln -s "$root" "$home/.local/share/skein"
}
install_nvim() { HOME="$home" bash -eu "$root/install/packaging/nvim.sh" || fail "nvim.sh fails ($1)"; }
link_theme() { HOME="$home" PATH="$bin:$PATH" bash "$root/install/config/theme.sh" >/dev/null 2>&1; }

# Git would leave an ignored file of the setup out of a commit
if [[ -e $root/.git ]]; then
  ignored="$(cd "$root" && find default/nvchad -type f | git check-ignore --no-index --stdin 2>&1)"
  [[ -z $ignored ]] || fail "Git ignores: $ignored"
fi

# The installer
new_home fresh
install_nvim fresh
diff -r "$root/default/nvchad" "$home/.config/nvim" >/dev/null || fail "a new home does not get default/nvchad"
[[ -w $home/.config/nvim/lazy-lock.json ]] || fail "lazy-lock.json is not writable"
link_theme
[[ ! -e $home/.config/nvim/lua/plugins/skein-theme.lua && ! -L $home/.config/nvim/lua/plugins/skein-theme.lua ]] ||
  fail "the LazyVim theme file is linked into NvChad"

new_home lazyvim
mkdir -p "$home/.config/nvim/lua/config" "$home/.config/nvim/lua/plugins"
touch "$home/.config/nvim/lua/config/lazy.lua"
install_nvim LazyVim
[[ ! -e $home/.config/nvim/init.lua ]] || fail "the installer writes into a LazyVim setup"
link_theme
[[ -L $home/.config/nvim/lua/plugins/skein-theme.lua ]] || fail "LazyVim does not get the theme file"

new_home own
mkdir -p "$home/.config/nvim"
echo mine >"$home/.config/nvim/init.lua"
install_nvim own
[[ $(find "$home/.config/nvim" -type f) == */init.lua && $(<"$home/.config/nvim/init.lua") == mine ]] ||
  fail "the installer changes a setup of your own"

new_home link
ln -s "$home/nowhere" "$home/.config/nvim"
install_nvim link
[[ -L $home/.config/nvim && ! -e $home/nowhere ]] || fail "the installer follows or replaces a link"

# The migration is too large to run here: it must not use the installer, which now sets up NvChad
! grep -q 'packaging/nvim.sh' "$root/migrations/1783063963.sh" || fail "an update replaces LazyVim with NvChad"

# Every theme
new_home themes
next="$home/.config/skein/current/next-theme"
mkdir -p "$work/rendered"
for theme in "$root"/themes/*/; do
  theme=${theme%/}
  rm -rf "$next"
  mkdir -p "$next"
  cp "$theme/colors.toml" "$next/"
  HOME="$home" bash "$root/libexec/skein-theme-set-templates" || fail "${theme##*/}: the templates fail"
  cp "$next/nvchad-theme.lua" "$work/rendered/${theme##*/}.lua" || fail "${theme##*/}: no nvchad-theme.lua"
done

cat >"$work/themes.lua" <<'LUA'
local root, rendered, home = arg[1], arg[2], arg[3]
local overrides = 0
package.preload["base46"] = function()
  return {
    override_theme = function(theme)
      overrides = overrides + 1
      return theme
    end,
  }
end
local fallback = {}
package.preload["base46.themes.onedark"] = function()
  return fallback
end

local count = 0
for name in vim.fs.dir(rendered) do
  local theme = dofile(rendered .. "/" .. name)
  assert(theme.type == "dark" or theme.type == "light", name .. ": type")
  for _, base in ipairs { "base_30", "base_16" } do
    assert(next(theme[base]), name .. ": no " .. base)
    for key, value in pairs(theme[base]) do
      assert(value:match "^#%x%x%x%x%x%x$", name .. ": " .. key .. " is " .. value)
    end
  end
  count = count + 1
end
assert(count > 20, "found " .. count .. " themes")

-- through Skein's NvChad theme
vim.env.HOME = home
local loader = root .. "/default/nvchad/lua/themes/skein.lua"
local current = home .. "/.config/skein/current/theme"
assert(dofile(loader) == fallback, "no fallback without a theme")
vim.fn.mkdir(current, "p")
for _, content in ipairs { "not lua (", "return 1", "error 'broken'" } do
  vim.fn.writefile({ content }, current .. "/nvchad-theme.lua")
  assert(dofile(loader) == fallback, "no fallback for: " .. content)
end
vim.uv.fs_copyfile(rendered .. "/nord.lua", current .. "/nvchad-theme.lua")
overrides = 0
assert(dofile(loader).base_16.base00 == "#2e3440", "the current theme is not loaded")
assert(overrides == 1, "override_theme ran " .. overrides .. " times")
LUA
nvim --clean -l "$work/themes.lua" "$root" "$work/rendered" "$work/themes-home" || fail "the NvChad themes are not right"

# A theme switch
for cmd in nvim timeout; do
  mkdir -p "$work/spy"
  printf '#!/bin/sh\necho "%s $*" >>"$HOME/ran"\n' "$cmd" >"$work/spy/$cmd"
done
chmod +x "$work/spy"/*
switch() { HOME="$home" PATH="$work/spy:$PATH" bash "$root/libexec/skein-theme-set-nvchad" || fail "the theme switch fails ($1)"; }
plugins() { mkdir -p "$home/.local/share/nvim/lazy"/{lazy.nvim,NvChad,base46,ui}; }

new_home switch-lazyvim
mkdir -p "$home/.config/nvim/lua/config"
plugins
switch LazyVim
[[ ! -e $home/ran ]] || fail "a theme switch runs Neovim for LazyVim"

new_home switch-hook
mkdir -p "$home/.config/nvim/lua/themes"
cp "$work/rendered/nord.lua" "$home/.config/nvim/lua/themes/skein.lua" # what a hook of your own writes there
plugins
switch "own hook"
[[ ! -e $home/ran ]] || fail "a theme switch takes a generated theme file for Skein's"

new_home switch-skein
install_nvim switch
switch "no plugins"
[[ ! -e $home/ran ]] || fail "a theme switch runs Neovim without its plugins"
plugins
switch Skein
grep -q '^timeout .*nvim --headless' "$home/ran" || fail "a theme switch does not renew NvChad's colors"

# What Mason is asked for
cat >"$work/mason.lua" <<'LUA'
local asked, enabled, here = {}, {}, {}
for program in (arg[2] or ""):gmatch "%S+" do
  here[program] = true
end
package.preload["nvchad.configs.lspconfig"] = function()
  return { defaults = function() end }
end
package.preload["mason-registry"] = function()
  return {
    refresh = function(done)
      done()
    end,
    get_package = function(name)
      return {
        is_installed = function()
          return false
        end,
        is_installing = function()
          return false
        end,
        install = function()
          table.insert(asked, name)
        end,
      }
    end,
  }
end
vim.fn.executable = function(program)
  return here[program] and 1 or 0
end
vim.lsp.enable = function(servers, on)
  if on ~= false then
    vim.list_extend(enabled, servers)
  end
end
vim.notify = function() end
vim.schedule = function(f)
  f()
end
dofile(arg[1] .. "/default/nvchad/lua/configs/lspconfig.lua")
io.write(table.concat(asked, " "), "|", table.concat(enabled, " "))
LUA
mason() { # <programs on the computer> <wanted from Mason|enabled servers>
  local got
  got="$(HOME="$work" nvim --clean -l "$work/mason.lua" "$root" "$1" 2>&1)"
  [[ $got == "$2" ]] || fail "with '$1', Mason and the servers: $got"
}
mason "" "|"
mason go "gopls goimports stylua|"
mason npm "vtsls vue-language-server html-lsp css-lsp prettier stylua|"
mason "npm vtsls vue-language-server prettier" "html-lsp css-lsp stylua|vtsls vue_ls"
mason "gopls goimports stylua vue-language-server" "|gopls"

# The first start without a network
printf '#!/bin/sh\necho "$*" >>"$HOME/git-ran"\nexit 128\n' >"$work/spy/git"
chmod +x "$work/spy/git"
rm "$work/spy/nvim" "$work/spy/timeout"
start() { # [<variable>=<value>]
  output="$(env HOME="$home" PATH="$work/spy:$PATH" "$@" nvim --headless "$home/file.lua" \
    "+sleep 300m" "+lua io.write('opened ' .. vim.fn.expand('%:t'))" +qa 2>&1)" || fail "Neovim fails to start: $output"
}
line="Skein: Neovim's plugins need a network the first time. Start Neovim again when you are online."
new_home offline
install_nvim offline
mkdir -p "$home/.local/share/nvim/lazy/lazy.nvim/.git"
start
[[ $output == *"$line"* && $output == *"opened file.lua"* ]] || fail "without a network: $output"
[[ $output != *Error* && $output != *E[0-9][0-9]* ]] || fail "errors without a network: $output"
[[ ! -e $home/.local/share/nvim/lazy/lazy.nvim && ! -e $home/.local/share/nvim/lazy/lazy.nvim.partial ]] ||
  fail "a half downloaded lazy.nvim stays"
rm "$home/git-ran"
start SKEIN_NVIM_NO_INSTALL=1
[[ ! -e $home/git-ran && $output != *"$line"* ]] || fail "SKEIN_NVIM_NO_INSTALL downloads or complains: $output"

# The first start checks out lazy.nvim and NvChad at their locked commits: a git stand-in that downloads
cat >"$work/spy/git" <<'SH'
#!/bin/sh
echo "$*" >>"$HOME/git-ran"
case $* in
clone*folke/lazy.nvim*)
  for last; do :; done
  mkdir -p "$last/lua/lazy" && echo 'return { setup = function() end }' >"$last/lua/lazy/init.lua"
  ;;
clone*NvChad/NvChad*)
  for last; do :; done
  mkdir -p "$last/lua/nvchad/plugins" && touch "$last/lua/nvchad/plugins/init.lua"
  ;;
esac
SH
new_home locked
install_nvim locked
output="$(env HOME="$home" PATH="$work/spy:$PATH" nvim --headless +qa 2>&1)"
for name in lazy.nvim NvChad; do
  commit="$(sed -n "s/.*\"$name\": .*\"commit\": \"\([0-9a-f]*\)\".*/\1/p" "$root/default/nvchad/lazy-lock.json")"
  [[ -n $commit ]] && grep -q "/lazy/$name\.partial checkout --quiet $commit\$" "$home/git-ran" ||
    fail "$name is not checked out at its locked commit: $output"
done

# A plugin whose download failed keeps its locked commit: a stand-in lazy.nvim says which entries its
# lazy-lock.json writer is told to keep
new_home pinned
install_nvim pinned
data="$home/.local/share/nvim"
mkdir -p "$data/lazy/lazy.nvim/lua/lazy/core" "$data/lazy/lazy.nvim/lua/lazy/manage" "$data/lazy/lazy.nvim/lua/lazy/view" \
  "$data/lazy/NvChad/lua/nvchad/plugins" "$data/lazy/base46/lua" "$data/lazy/ui/lua" "$data/base46"
touch "$data/lazy/NvChad/lua/nvchad/plugins/init.lua" "$data/base46/"{defaults,statusline}
cat >"$data/lazy/lazy.nvim/lua/lazy/core/config.lua" <<'LUA'
return {
  spec = { ignore_installed = { kept = true } },
  plugins = { here = { _ = { installed = true } }, failed = { _ = { installed = vim.env.ALL_INSTALLED } } },
}
LUA
echo 'return { has_errors = function() return false end }' >"$data/lazy/lazy.nvim/lua/lazy/core/plugin.lua"
cat >"$data/lazy/lazy.nvim/lua/lazy/view/init.lua" <<'LUA'
local buf = vim.api.nvim_create_buf(false, true)
vim.bo[buf].bufhidden = "wipe"
local win = vim.api.nvim_open_win(buf, false, { relative = "editor", row = 0, col = 0, width = 1, height = 1 })
local ns = vim.api.nvim_create_namespace("lazy")
vim.diagnostic.set(ns, buf, { { lnum = 0, col = 0, message = "x" } })
local function close()
  io.write("; window closed")
  -- As in a first start, where lazy's scheduled close can run inside an autocommand, which blocks BufWipeout
  vim.api.nvim_create_autocmd("User", { pattern = "Close", callback = function() vim.api.nvim_win_close(win, true) end })
  vim.api.nvim_exec_autocmds("User", { pattern = "Close" })
  if vim.api.nvim_buf_is_valid(buf) then
    vim.diagnostic.reset(ns, buf)
    vim.api.nvim_buf_delete(buf, { force = true })
  end
  io.write(pcall(vim.diagnostic.config, {}) and "; diagnostics cleared" or "; diagnostics left behind")
end
return {
  visible = function() return true end,
  view = { buf = buf, close = close },
}
LUA
cat >"$data/lazy/lazy.nvim/lua/lazy/manage/lock.lua" <<'LUA'
local spec = require("lazy.core.config").spec
return {
  update = function()
    io.write("keeps " .. table.concat(vim.fn.sort(vim.tbl_keys(spec.ignore_installed)), " "))
  end,
}
LUA
cat >"$data/lazy/lazy.nvim/lua/lazy/init.lua" <<'LUA'
return {
  setup = function()
    require("lazy.manage.lock").update()
    io.write("; then " .. table.concat(vim.tbl_keys(require("lazy.core.config").spec.ignore_installed), " "))
  end,
}
LUA
output="$(env HOME="$home" PATH="$work/spy:$PATH" SKEIN_NVIM_NO_INSTALL=1 nvim --headless +qa 2>&1)"
[[ $output == *"keeps failed kept; then kept"* ]] || fail "the locked commit of a failed plugin: $output"
[[ $output != *"window closed"* ]] || fail "the installer's window closes over a failure: $output"
output="$(env HOME="$home" PATH="$work/spy:$PATH" SKEIN_NVIM_NO_INSTALL=1 ALL_INSTALLED=1 nvim --headless +qa 2>&1)"
[[ $output == *"window closed"* ]] || fail "the installer's window stays after an installation: $output"
[[ $output == *"diagnostics cleared"* ]] || fail "closing the installer's window leaves its diagnostics: $output"
[[ -d $data/nvnotify1 ]] || fail "NvChad's news popup is not turned off"

# Installing the parsers says one line, and keeps nvim-treesitter's own back until it is done
cat >"$work/parsers.lua" <<'LUA'
package.path = arg[1] .. "/default/nvchad/lua/?.lua;" .. arg[1] .. "/default/nvchad/lua/?/init.lua;" .. package.path
local said, done = {}, nil
local function info() end
local logger = { info = info }
package.loaded["nvim-treesitter.log"] = { Logger = logger }
package.loaded["nvim-treesitter"] = {
  setup = function() end,
  get_installed = function() return {} end,
  install = function()
    return { await = function(_, callback) done = callback end }
  end,
}
vim.fn.executable = function() return 1 end
vim.notify = function(message) table.insert(said, message) end
for _, spec in ipairs(require "plugins") do
  if spec[1] == "nvim-treesitter/nvim-treesitter" then
    spec.config()
  end
end
local quiet = logger.info ~= info
done()
io.write(table.concat(said, "|"), " ", tostring(quiet), " ", tostring(logger.info == info))
LUA
output="$(HOME="$work" nvim --clean -l "$work/parsers.lua" "$root" 2>&1)"
[[ $output == "Skein: preparing syntax colours in the background true true" ]] || fail "installing the parsers: $output"

# The tmux key list
cat >"$work/tmux.conf" <<'CONF'
set -g prefix C-Space
bind -N "Two  words; and more" a display "x"
bind -N 'Single quoted note' -n M-b kill-pane
bind -N Bare -T copy-mode-vi v send -X begin-selection
bind c new-window -c "#{pane_current_path}"
CONF
output="$(bash "$root/libexec/skein-menu-tmux-keybindings" --print --config "$work/tmux.conf")"
for expected in "PREFIX + a|Two words; and more" "ALT + B|Single quoted note" "COPY MODE + v|Bare" "PREFIX + c|New window"; do
  grep -qxF "$(printf '%-32s → %s' "${expected%|*}" "${expected#*|}")" <<<"$output" ||
    fail "the tmux key list lacks '$expected': $output"
done
# Every key of Skein's tmux.conf is described
! grep -E '^bind ' "$root/config/tmux/tmux.conf" | grep -v '^bind -N ' || fail "a tmux key without a description"

exit "$failed"
