-- Quest and campaign formatters (require("modules.cpquest.format")):
-- modules/cpquest/process.lua's values as value widgets' show and color.
local theme = require("client.ui.theme")
local F = require("client.ui.format")
local paint = require("client.ui.screen").paint
local num, floor, fmt = F.num, math.floor, string.format

-- The target lines' colors, the quest's and the campaign's
theme.define("target", "Quest and campaign targets (info pane)", {
  { "area",  theme.cyan,    "the area" },
  { "room",  theme.blue,    "the room" },
  { "mob",   theme.magenta, "the mob" },
  { "gone",  theme.red,     "the room, when the target is killed or gone" },
})

local M = {}

-- " (MAZE 23)": a maze room (process: the quest's or campaign's maze)
function M.maze(n) if n then return paint(theme.caution, " (MAZE " .. n .. ")") end end

-- The quest ----------------------------------------------------------------

-- The quest's time: "12m left" (red under 5), "killed, return to QM"
local minutes = F.rule({ 5 }, { "danger", "value" })
function M.quest_left(v) return v == "K" and "killed, return to QM" or num(v) .. "m left" end
function M.quest_left_color(v) return v == "K" and theme.danger or minutes(v) end

-- QST: minutes (red under 3), RD, AC (red after the warning), "--"
-- (theme.quest comes with its module: read when drawn)
local qst_minutes = F.rule({ 3 }, { "danger", "value" })
local COLOR = { RD = function() return theme.quest.ready end, ACW = function() return theme.danger end,
                AC = function() return theme.quest.active end, ["--"] = function() return theme.unavailable end }
function M.qst(k) return k == "ACW" and "AC" or tostring(k) end
function M.qst_color(k) return type(k) == "number" and qst_minutes(k) or COLOR[k]() end

-- The campaign -------------------------------------------------------------

-- "3 left, 2d 4h" / "3 left, 5h 12m"
function M.cp_left(v)
  local m = v % 10000000
  local d, h = floor(m / 1440), floor(m % 1440 / 60)
  local t = d > 0 and fmt("%dd %dh", d, h) or fmt("%dh %dm", h, m % 60)
  return num(floor(v / 10000000)) .. " left, " .. t
end

-- the room (blue), or "killed - cn for next" (red)
function M.cp_room(v) return v == true and "killed - cn for next" or v end
function M.cp_room_color(v) return v == true and theme.target.gone or theme.target.room end

return M
