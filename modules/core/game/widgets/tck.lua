-- TCK (require("modules.core.game.widgets.tck")): "TCK 22|06", the
-- seconds to the next tick (red under 10; " 9" under 10, so the "|" stays
-- put), a muted "|", then the game's hour (00 to 23:
-- modules/core/game/clock.lua). Until known: "--" for either. Always 9
-- columns, the label with them.
local widget = require("client.ui.widget")
local theme = require("client.ui.theme")
local paint = require("client.ui.screen").paint

local NEVER, NONE = math.huge, 99

-- hour and seconds as one number, hour * 100 + seconds (NONE: not known),
-- so the widget redraws only when what's shown changes; then the seconds
-- until the count moves on
local function process(at, hour, now)
  local s, nxt = nil, NEVER
  if at then
    s = at - now
    if s > 0 then nxt = 1 else s = 0 end
  end
  return (hour or NONE) * 100 + (s or NONE), nxt
end

-- n in two columns: fmt "%02d" (06) or "%2d" ( 6); "--" while not known
local function two(n, color, fmt)
  if n == NONE then return paint(theme.unavailable, "--") end
  return paint(color, string.format(fmt, n))
end

local function format(v)
  local h, s = math.floor(v / 100), v % 100
  return "TCK " .. two(s, s < 10 and theme.danger or theme.value, "%2d")
    .. paint(theme.muted, "|") .. two(h, theme.value, "%02d")
end

return widget.widget { source = { "tick", "clock.hour" }, every = 1, process = process, format = format }
