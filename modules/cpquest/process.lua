-- Quest and campaign processors (require("modules.cpquest.process")):
-- modules/cpquest/quest.lua's data (quest.*) and campaign.lua's (cp.*).
local mins_left = require("client.ui.process").mins_left
local num = require("client.ui.format").num
local NEVER = math.huge

local P = {}

-- The target's mob with its keyword, "a goblin (goblin)"; nil while not
-- on. The quest's and the campaign's (source: <prefix>.on, .mob, .keyword)
function P.mob(on, mob, kw)
  if on and mob then return kw and (mob .. " (" .. kw .. ")") or mob end
end

-- The quest ----------------------------------------------------------------

-- The quest's time: minutes left, or "K" once the target is killed; nil
-- while there's no quest. (source: quest.on, quest.killed, quest.ends)
function P.quest_left(on, killed, ends, now)
  if not on then return nil, NEVER end
  if killed then return "K", NEVER end
  return mins_left(ends, now)
end

-- QST (status bar): minutes until you can quest, "RD" ready, "AC" on one
-- ("ACW" after the warning), "--" not known. (source: quest.state,
-- quest.ready_at, quest.warn)
function P.qst(state, at, warn, now)
  if state == "wait" and at and at > now then return (mins_left(at, now)) end
  if state == "wait" or state == "ready" then return "RD" end
  if state == "active" then return warn and "ACW" or "AC" end
  return "--"
end

-- The campaign -------------------------------------------------------------

-- Targets left and minutes left in one integer: count * 10000000 + minutes
-- (source: cp.on, cp.count, cp.ends)
function P.cp_left(on, count, ends, now)
  if on and count and ends then
    local m, nxt = mins_left(ends, now)
    return count * 10000000 + m, nxt
  end
end

-- The area, with "k of n" when known (source: cp.on, cp.area, cp.area_k,
-- cp.area_n)
function P.cp_area(on, area, k, n)
  if not (on and area) then return nil end
  if n and k then return area .. " (" .. num(k) .. " of " .. num(n) .. ")" end
  return area
end

-- The room, or true once the target is killed (source: cp.on, cp.killed,
-- cp.room)
function P.cp_room(on, killed, room)
  if not on then return nil end
  if killed then return true end
  return room
end

-- MAZE / DEAD: the flag while on (source: cp.on, cp.maze or cp.dead)
function P.cp_flag(on, f) return on and f or nil end

return P
