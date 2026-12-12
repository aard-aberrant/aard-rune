-- Your character's gold, points and stats (require("modules.charinfo")), from GMCP char.worth and
-- char.stats - data only: the info pane
-- shows it (widgets/charinfo.lua, placed by display/info.lua).
-- The minimums below which the pane shows red: the defaults; your subclass's
-- section of private/playerdata/classes.lua (modules/core/player/init.lua) may set
-- its own: hr_min, dr_min, stat_min, and stat_ignore (the stats not
-- checked; default int). Read again when the subclass changes.
local util = require("client.util")
local game = require("modules.core.game")   -- char.worth, char.stats, the subclass
local view = require("client.ui.view")
local player = require("modules.core.player")   -- the subclass's minimums

local DEF_HR, DEF_DR, DEF_STAT = 1600, 2000, 600
local DEF_IGNORE = { "int" }
-- The ignored stats as one text value, space-separated with a space at
-- each end (" int dex "), so a check is one find and a change one compare
local function ignore_text(list)
  local t = {}
  for _, s in ipairs(list) do t[#t + 1] = tostring(s):lower() end
  return " " .. table.concat(t, " ") .. " "
end
local mins_for   -- the subclass they were read for

local STATS = { "str", "int", "wis", "con", "dex", "luck" }
local decls = {
  ["charinfo.gold"]     = { "number", "gold on hand; nil until GMCP char.worth" },
  ["charinfo.bank"]     = { "number", "gold in the bank" },
  ["charinfo.worth"]    = { "number", "gold on hand and in the bank" },
  ["charinfo.known"]    = { "boolean", "GMCP char.worth has come (true from then on)" },
  ["charinfo.qp"]       = { "number", "quest points" },
  ["charinfo.tp"]       = { "number", "trivia points" },
  ["charinfo.trains"]   = { "number", "trains" },
  ["charinfo.hr"]       = { "number", "hitroll; nil until GMCP char.stats" },
  ["charinfo.dr"]       = { "number", "damroll" },
  ["charinfo.hr_min"]   = { "number", "the hitroll your subclass should have" },
  ["charinfo.dr_min"]   = { "number", "the damroll your subclass should have" },
  ["charinfo.stat_min"] = { "number", "the least a stat should be" },
  ["charinfo.stat_ignore"] = { "text", "the stats not checked against stat_min, as \" int dex \"" },
}
for _, k in ipairs(STATS) do decls["charinfo." .. k] = { "number", k .. " (char.stats)" } end
local A = view.provides("aard.charinfo", "your gold, points and stats, from GMCP char.worth / char.stats", decls)
A.set("charinfo.hr_min", DEF_HR); A.set("charinfo.dr_min", DEF_DR); A.set("charinfo.stat_min", DEF_STAT)
A.set("charinfo.stat_ignore", ignore_text(DEF_IGNORE))

local function num(t, k) return t and tonumber(t[k]) end
-- Each package sets only its own values (a char.worth leaves the stats alone)
local function worth()
  local w = game.worth
  local gold, bank = num(w, "gold"), num(w, "bank")
  A.set("charinfo.gold", gold); A.set("charinfo.bank", bank)
  A.set("charinfo.worth", gold and bank and gold + bank or nil)
  A.set("charinfo.known", gold ~= nil and bank ~= nil)
  A.set("charinfo.qp", num(w, "qp")); A.set("charinfo.tp", num(w, "tp")); A.set("charinfo.trains", num(w, "trains"))
  A.publish()
end
local function stats()
  local s = game.stats
  A.set("charinfo.hr", num(s, "hr")); A.set("charinfo.dr", num(s, "dr"))
  for _, k in ipairs(STATS) do A.set("charinfo." .. k, num(s, k)) end
  A.publish()
end
rune.gmcp.on("char.worth", worth, { name = "charinfo_char.worth" })
rune.gmcp.on("char.stats", stats, { name = "charinfo_char.stats" })

-- A new subclass (modules/core/game/init.lua has stored char.base already)
-- or level (char.status; classes.lua may set them per level): its minimums
local mins_lvl
local function mins()
  local sub = game.subclass
  if not sub or (sub == mins_for and game.level == mins_lvl) then return end
  mins_for, mins_lvl = sub, game.level
  local C = player.class(sub) or {}
  A.set("charinfo.hr_min", C.hr_min or DEF_HR)
  A.set("charinfo.dr_min", C.dr_min or DEF_DR)
  A.set("charinfo.stat_min", C.stat_min or DEF_STAT)
  A.set("charinfo.stat_ignore", ignore_text(type(C.stat_ignore) == "table" and C.stat_ignore or DEF_IGNORE))
  A.publish()
end
rune.gmcp.on("char.base", function() mins() end, { name = "charinfo_class_mins" })
rune.gmcp.on("char.status", function() mins() end, { name = "charinfo_level_mins" })

worth(); stats()   -- what game has already (a /reload)

return {}
