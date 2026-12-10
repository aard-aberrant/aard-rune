-- The theme: your changes to the colors. /theme lists every name you can
-- set here, in its colors, with what it's made of and where it shows;
-- anything not set keeps its default (client/ui/theme.lua). Change, then /reload.
-- Keep your own in private/display/theme.lua: when it exists, it's read
-- in place of this file.
--
-- Two kinds of name:
--   palette  theme.yellow, theme.gray, theme.green_tc ... - change one and
--            every role built on it follows
--   roles    theme.caution, theme.quest.ready, theme.map.me ... - change
--            one and only it does
-- A value is any theme name - palette, role or group: theme.yellow,
-- theme.caution, theme.map.me - as changed here, or a color from
-- client/ui/colors.lua (colors.amber_tc). bg(x) is x's background; mix(...) puts
-- several together. For example:
--   theme.yellow           = colors.amber_tc               -- every yellow role
--   theme.caution          = theme.orange_tc               -- only caution
--   theme.bcc.hot1         = theme.caution                 -- follows caution
--   theme.group.title_band = bg(theme.black_tc)
-- A palette name can be only a client/ui/colors.lua color. A loop (a = theme.b,
-- b = theme.a) is warned about.
local theme = ...
local colors = require("client.ui.colors")
local bg, mix = colors.bg, colors.mix
