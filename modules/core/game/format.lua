-- Game formatters (require("modules.core.game.format")): the enemy (its health and
-- name) - green nearly dead, else red - or your state (no color).
--   M.enemy_or_state(w)   a show function: the enemy cut to w columns (the
--                         layout's slot), your state as it is
local theme = require("client.ui.theme")
local colors = require("client.ui.colors")
local width = require("client.ui.screen").width

local M = {}

function M.enemy_or_state(w)
  return function(k)
    local s = k:sub(2)
    if k:sub(1, 1) ~= "s" and width(s) > w then s = colors.crop(s, w - 1):gsub("\27%[0m$", "") .. "…" end
    return s
  end
end

function M.enemy_or_state_color(k)
  local b = k:sub(1, 1)
  return b == "g" and theme.good or b == "d" and theme.danger or nil
end

return M
