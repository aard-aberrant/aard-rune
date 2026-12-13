-- Quest and campaign formatters (require("modules.cpquest.format")):
-- modules/cpquest/process.lua's values as value widgets' show and color.
local theme = require("client.ui.theme")
local colors = require("client.ui.colors")
local F = require("client.ui.format")
local paint = require("client.ui.screen").paint
local RESET = colors.RESET or "\27[0m"
local num, floor, fmt = F.num, math.floor, string.format

-- The target lines' colors, the quest's and the campaign's
theme.define("target", "Quest and campaign targets (info and list panes)", {
  { "area",  theme.cyan,    "the area" },
  { "room",  theme.blue,    "the room" },
  { "mob",   theme.magenta, "the mob" },
  { "gone",  theme.red,     "the room, when the target is killed or gone" },
  { "list_mob",  theme.sky_tc, "a campaign mob still to kill (the list pane)" },
  { "list_area", theme.cyan,   "a campaign mob's area (the list pane)" },
  { "list_current", colors.bg(theme.slate_tc), "the current mob's row, behind it (the list pane)" },
})

local M = {}

-- " (MAZE 23)": a maze room (process: the quest's or campaign's maze)
function M.maze(n) if n then return paint(theme.caution, " (MAZE " .. n .. ")") end end

-- The quest ----------------------------------------------------------------

-- The quest's time: "12m left" (red under 5), "killed, return to QM"
local minutes = F.rule({ 5 }, { "danger", "value" })
function M.quest_left(v) return v == "K" and "killed, return to QM" or num(v) .. "m left" end
function M.quest_left_color(v) return v == "K" and theme.danger or minutes(v) end

-- QST: minutes (red under 3), RD, AC (red after the warning)
-- (theme.quest comes with its module: read when drawn)
local qst_minutes = F.rule({ 3 }, { "danger", "value" })
local COLOR = { RD = function() return theme.quest.ready end, ACW = function() return theme.danger end,
                AC = function() return theme.quest.active end }
function M.qst(k) return k == "ACW" and "AC" or tostring(k) end
function M.qst_color(k) return type(k) == "number" and qst_minutes(k) or COLOR[k]() end

-- The campaign -------------------------------------------------------------

-- "3 of 18 left, 2d 4h" / "3 of 18 left, 5h 12m"
function M.cp_left(v)
  local m = v % 1e7
  local d, h = floor(m / 1440), floor(m % 1440 / 60)
  local t = d > 0 and fmt("%dd %dh", d, h) or fmt("%dh %dm", h, m % 60)
  return num(floor(v / 1e9)) .. " of " .. num(floor(v % 1e9 / 1e7)) .. " left, " .. t
end

-- A row of the campaign's list: the mob, cut to leave room for " (where)",
-- where at most 10. The mob: to kill list_mob, the current one in the
-- target's color, dead (not repopped) red; where in list_area. The current
-- one's row on list_current, the pane's width
local MOB = { l = function() return theme.target.list_mob end, c = function() return theme.target.mob end,
              d = function() return theme.danger end }
function M.cp_target(v, _, cols)
  local st, mob, where = v:sub(1, 1), v:match("^.(.-)\1(.*)$")
  where = where:sub(1, 10)
  mob = mob:sub(1, math.max((cols or 44) - #where - 3, 10))
  if st == "c" then
    local w = #mob + #where + 3
    return theme.target.list_current.on .. theme.target.mob.on .. mob .. " " .. theme.target.list_area.on
      .. "(" .. where .. ")" .. string.rep(" ", (cols or w) - w) .. RESET
  end
  return paint(MOB[st](), mob) .. " " .. paint(theme.target.list_area, "(" .. where .. ")")
end

-- the room (blue), or "killed" (red) until the next is picked
function M.cp_room(v) return v == true and "killed" or v end
function M.cp_room_color(v) return v == true and theme.target.gone or theme.target.room end

return M
