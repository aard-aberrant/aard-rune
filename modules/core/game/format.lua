-- Game formatters (require("modules.core.game.format")): the text and
-- colors of the game's widgets (widgets/).
--   M.aln_color(a)   alignment: red under -875, cyan between, green over 875
--   M.aln_num(a)     the number in that color (modules/align's ALN too)
--   M.enemy(w)       a show function: the enemy cut to w columns
--   M.enemy_color    green nearly dead, else red
local theme = require("client.ui.theme")
local colors = require("client.ui.colors")
local screen = require("client.ui.screen")
local F = require("client.ui.format")
local width, paint = screen.width, screen.paint

local M = {}

M.aln_color = F.rule({ -875, 876 }, { "danger", "value", "good" })
function M.aln_num(a) return paint(M.aln_color(a), F.num(a)) end

function M.enemy(w)
  return function(k)
    local s = k:sub(2)
    if width(s) > w then s = colors.crop(s, w - 1):gsub("\27%[0m$", "") .. "…" end
    return s
  end
end

function M.enemy_color(k) return k:sub(1, 1) == "g" and theme.good or theme.danger end

return M
