-- Your account (require("modules.account")), from GMCP char.worth and
-- char.stats (tt++ account.tin) - data only: the info pane (data/layout/info.lua)
-- shows it.
-- The minimums below which the pane shows red: the defaults
-- (conf/equipment.tin); your subclass's section of data/player.lua
-- (modules/player.lua) may set its own: hr_min, dr_min, stat_min, and
-- stat_ignore (the stats not checked; default int). Read again when the
-- subclass changes.
local util = require("lib.util")
local game = require("modules.game")   -- char.worth, char.stats, the subclass
local view = require("ui.view")
local player = require("modules.player")   -- the subclass's minimums

player.needs("modules.account", {
  hr_min = { "the info pane's account view shows HR in red below this (default 1600)", optional = true },
  dr_min = { "the info pane's account view shows DR in red below this (default 2000)", optional = true },
  stat_min = { "the info pane's account view shows a stat in red below this (default 600)", optional = true },
  stat_ignore = { "the stats the info pane doesn't check against stat_min, of str int wis dex con luck (default { \"int\" })", optional = true },
}, { subclass = true })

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
  ["acct.gold"]     = { "number", "gold on hand; nil until GMCP char.worth" },
  ["acct.bank"]     = { "number", "gold in the bank" },
  ["acct.worth"]    = { "number", "gold on hand and in the bank" },
  ["acct.known"]    = { "boolean", "GMCP char.worth has come (true from then on)" },
  ["acct.qp"]       = { "number", "quest points" },
  ["acct.tp"]       = { "number", "trivia points" },
  ["acct.trains"]   = { "number", "trains" },
  ["acct.hr"]       = { "number", "hitroll; nil until GMCP char.stats" },
  ["acct.dr"]       = { "number", "damroll" },
  ["acct.hr_min"]   = { "number", "the hitroll your subclass should have" },
  ["acct.dr_min"]   = { "number", "the damroll your subclass should have" },
  ["acct.stat_min"] = { "number", "the least a stat should be" },
  ["acct.stat_ignore"] = { "text", "the stats not checked against stat_min, as \" int dex \"" },
}
for _, k in ipairs(STATS) do decls["acct." .. k] = { "number", k .. " (char.stats)" } end
local A = view.provides("aard.account", "your gold, points and stats, from GMCP char.worth / char.stats", decls)
A.set("acct.hr_min", DEF_HR); A.set("acct.dr_min", DEF_DR); A.set("acct.stat_min", DEF_STAT)
A.set("acct.stat_ignore", ignore_text(DEF_IGNORE))

local function num(t, k) return t and tonumber(t[k]) end
-- Each package sets only its own values (a char.worth leaves the stats alone)
local function worth()
  local w = game.worth
  local gold, bank = num(w, "gold"), num(w, "bank")
  A.set("acct.gold", gold); A.set("acct.bank", bank)
  A.set("acct.worth", gold and bank and gold + bank or nil)
  A.set("acct.known", gold ~= nil and bank ~= nil)
  A.set("acct.qp", num(w, "qp")); A.set("acct.tp", num(w, "tp")); A.set("acct.trains", num(w, "trains"))
  A.publish()
end
local function stats()
  local s = game.stats
  A.set("acct.hr", num(s, "hr")); A.set("acct.dr", num(s, "dr"))
  for _, k in ipairs(STATS) do A.set("acct." .. k, num(s, k)) end
  A.publish()
end
rune.gmcp.on("char.worth", worth, { name = "account_char.worth" })
rune.gmcp.on("char.stats", stats, { name = "account_char.stats" })

-- A new subclass (modules/game.lua has stored char.base already): its
-- minimums; /player set, unset or save: read again
local function mins(force)
  local sub = game.subclass
  if not sub or (sub == mins_for and not force) then return end
  mins_for = sub
  local C = player.class(sub) or {}
  A.set("acct.hr_min", C.hr_min or DEF_HR)
  A.set("acct.dr_min", C.dr_min or DEF_DR)
  A.set("acct.stat_min", C.stat_min or DEF_STAT)
  A.set("acct.stat_ignore", ignore_text(type(C.stat_ignore) == "table" and C.stat_ignore or DEF_IGNORE))
  A.publish()
end
rune.gmcp.on("char.base", function() mins() end, { name = "account_class_mins" })
player.on_change(function() mins(true) end)

worth(); stats()   -- what game has already (a /reload)

return {}
