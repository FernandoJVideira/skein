-- Refer to https://wiki.hypr.land/Configuring/Basics/Variables/

-- Liquid Glass (Settings > Appearance) edges windows with a pale glass rim instead of a coloured line
local glass = require("default.hypr.glass_conf").enabled
local active_border_color = glass and { colors = { "rgba(ffffff80)", "rgba(ffffff30)" }, angle = 45 }
  or { colors = { "rgba(33ccffee)", "rgba(00ff99ee)" }, angle = 45 }
local inactive_border_color = glass and "rgba(ffffff22)" or "rgba(595959aa)"

hl.config({
  general = {
    gaps_in = 5,
    gaps_out = 10,
    border_size = 1,

    col = {
      active_border = active_border_color,
      inactive_border = inactive_border_color,
    },

    resize_on_border = false,
    allow_tearing = false,
    layout = "dwindle",
  },

  decoration = {
    rounding = 6, -- one radius for windows and the shell (Skein.radius)

    -- Liquid Glass: deep, soft shadows and a heavy, saturated blur behind translucent surfaces
    shadow = {
      enabled = glass,
      range = 28,
      render_power = 3,
      color = "rgba(00000055)",
    },

    blur = glass and {
      enabled = true,
      size = 9,
      passes = 3,
      special = true,
      vibrancy = 0.45,
      vibrancy_darkness = 0.2,
      noise = 0.015,
      brightness = 1.0,
      contrast = 1.0,
    } or {
      enabled = true,
      size = 2,
      passes = 2,
      special = true,
      brightness = 0.60,
      contrast = 0.75,
    },
  },

  group = {
    col = {
      border_active = active_border_color,
      border_inactive = inactive_border_color,
    },

    groupbar = {
      font_size = 12,
      font_family = "monospace",
      font_weight_active = "ultraheavy",
      font_weight_inactive = "normal",
      indicator_height = 0,
      indicator_gap = 5,
      height = 22,
      gaps_in = 5,
      gaps_out = 0,
      text_color = "rgb(ffffff)",
      text_color_inactive = "rgba(ffffff90)",
      col = {
        active = "rgba(00000040)",
        inactive = "rgba(00000020)",
      },
      gradients = true,
      gradient_rounding = 0,
      gradient_round_only_edges = false,
    },
  },

  animations = {
    enabled = true,
  },
})

-- Default animations, see https://wiki.hypr.land/Configuring/Advanced-and-Cool/Animations/
-- The two speeds of the shell, in tenths of a second, and its curve (Easing.OutCubic)
-- skein-motion writes the word; Off is left to the reduce-motion toggle
local file = io.open(require("default.hypr.paths").state_home .. "/skein/motion")
local motion = file and file:read("l")
if file then
  file:close()
end
local speeds = ({ fast = { 0.72, 1.2 }, slow = { 1.8, 3 } })[motion] or { 1.2, 2 }
local fast, normal = speeds[1], speeds[2]
hl.curve("easeOutCubic", { type = "bezier", points = { { 0.33, 1 }, { 0.68, 1 } } })

local function animation(leaf, speed, style)
  hl.animation({ leaf = leaf, enabled = true, speed = speed, bezier = "easeOutCubic", style = style })
end

animation("global", normal)
animation("border", fast)
animation("windows", normal)
animation("windowsIn", normal, "popin 96%")
animation("windowsOut", fast, "popin 96%")
animation("fadeIn", fast)
animation("fadeOut", fast)
animation("fade", fast)
animation("layers", normal)
animation("layersIn", normal, "fade")
animation("layersOut", fast, "fade")
animation("fadeLayersIn", fast)
animation("fadeLayersOut", fast)
animation("workspaces", normal, "slide")
animation("specialWorkspace", normal, "slidevert")

hl.config({
  dwindle = {
    preserve_split = true,
    force_split = 2,
  },

  scrolling = {
    column_width = 0.49,
  },

  master = {
    new_status = "master",
  },

  misc = {
    disable_hyprland_logo = true,
    disable_splash_rendering = true,
    disable_scale_notification = true,
    focus_on_activate = true,
    anr_missed_pings = 3,
    on_focus_under_fullscreen = 1,
  },

  cursor = {
    hide_on_key_press = true,
    warp_on_change_workspace = 1,
  },

  binds = {
    hide_special_on_workspace_change = true,
  },

  xwayland = {
    force_zero_scaling = true,
  },

  ecosystem = {
    no_update_news = true,
  },
})
