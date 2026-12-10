-- Your colors: copy to private/display/theme.lua, which then replaces
-- display/theme.lua (see it for every way to set one). /theme lists the
-- names; change, then /reload. The file gets the theme as its argument.
local theme = ...
local colors = require("client.ui.colors")
local bg, mix = colors.bg, colors.mix

-- For example:
-- theme.group.title = mix(theme.underline, theme.yellow)   -- the group name, underlined
-- theme.reward.bg   = bg(theme.dark)                       -- the reward tab
