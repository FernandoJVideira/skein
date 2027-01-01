local palette = {
  active_border = { colors = { "rgba(56949fe6)", "rgba(907aa9e6)" }, angle = 45 },
  inactive_border = "rgba(cecacdaa)",
  background = "rgb(eff1f5)",
  group_active = "rgba(dfdad9cc)",
  group_inactive = "rgba(eff1f599)",
  text = "rgb(575279)",
  text_inactive = "rgba(57527990)",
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
