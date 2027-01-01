local palette = {
  active_border = { colors = { "rgba(ebbcbae6)", "rgba(c4a7e7e6)" }, angle = 45 },
  inactive_border = "rgba(44415aaa)",
  background = "rgb(020406)",
  group_active = "rgba(393552cc)",
  group_inactive = "rgba(19172499)",
  text = "rgb(e0def4)",
  text_inactive = "rgba(e0def490)",
}

hl.config({
  general = {
    gaps_in = 2,
    gaps_out = 4,
    col = {
      active_border = palette.active_border,
      inactive_border = palette.inactive_border,
    },
  },

  decoration = {
    dim_special = 0.45,
    dim_around = 0.5,

    blur = { enabled = false },
  },

  group = {
    col = {
      border_active = palette.active_border,
      border_inactive = palette.inactive_border,
    },
    groupbar = {
      text_color = palette.text,
      text_color_inactive = palette.text_inactive,
      col = {
        active = palette.group_active,
        inactive = palette.group_inactive,
      },
      gradients = false,
      indicator_height = 2,
    },
  },

  misc = {
    background_color = palette.background,
  },
})
