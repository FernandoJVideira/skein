# Ported from https://github.com/end-4/dots-hyprland (dots/.config/starship.toml).
# This file keeps that licence, COPYING.starship beside its template in Skein; the rest of Skein is MIT.
# SPDX-License-Identifier: GPL-3.0-only

add_newline = false
command_timeout = 200

format = """
$cmd_duration $directory$git_branch
  $character"""

[character]
success_symbol = "[ ](bold fg:{{ accent }})"
error_symbol = "[ ](bold fg:{{ red }})"

[git_branch]
style = "bg:{{ accent }}"
symbol = "󰘬"
truncation_length = 12
truncation_symbol = ""
format = " 󰜥 [](bold fg:{{ accent }})[$symbol $branch(:$remote_branch)](fg:{{ background }} bg:{{ accent }})[ ](bold fg:{{ accent }})"

[directory]
home_symbol = " "
read_only = "  "
style = "bg:{{ mix background foreground 18% }} fg:{{ foreground }}"
truncation_length = 2
truncation_symbol = ".../"
format = '[](bold fg:{{ mix background foreground 18% }})[󰉋 → $path]($style)[](bold fg:{{ mix background foreground 18% }})'

[directory.substitutions]
"Desktop" = "  "
"Documents" = "  "
"Downloads" = "  "
"Music" = " 󰎈 "
"Pictures" = "  "
"Videos" = "  "
"GitHub" = " 󰊤 "

[cmd_duration]
min_time = 0
format = '[](bold fg:{{ accent }})[󰪢 $duration](bold bg:{{ accent }} fg:{{ background }})[](bold fg:{{ accent }})'
