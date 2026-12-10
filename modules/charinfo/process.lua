-- charinfo processors (require("modules.charinfo.process")): modules/charinfo/init.lua's
-- data (charinfo.*). The info pane gates them on charinfo.known (client/ui/process.lua's
-- gate).
local floor = math.floor

local P = {}

-- HR or DR with its minimum, in one number: the value * 2, + 1 when under
-- the minimum; nil until both HR and DR are known (both shown or neither).
-- which: "hr" or "dr". (source: charinfo.hr, charinfo.dr, charinfo.hr_min or dr_min)
function P.vs_min(which)
  local hr_side = which == "hr"
  return function(hr, dr, m)
    local v = hr_side and hr or dr
    if hr and dr then return v * 2 + ((m and v < m) and 1 or 0) end
  end
end

-- The stats under the minimum, but for the ignored ones: "STR 20\1LCK 18";
-- nil when none (source: charinfo.str, int, wis, con, dex, luck, then
-- charinfo.stat_min, charinfo.stat_ignore - " int dex ")
P.STATS = { "str", "int", "wis", "con", "dex", "luck" }
local STATS, NS = P.STATS, #P.STATS
local num = require("client.ui.format").num
function P.low_stats(...)
  local v = { ... }
  local m, ign, out = v[NS + 1], v[NS + 2] or "", {}
  if not m then return nil end
  for k, st in ipairs(STATS) do
    if v[k] and v[k] < m and not ign:find(" " .. st .. " ", 1, true) then out[#out + 1] = (st == "luck" and "LCK" or st:upper()) .. " " .. num(v[k]) end
  end
  if #out > 0 then return table.concat(out, "\1") end
end

return P
