-- Sea King's Dominion (the epic). Only while you're in the seaking zone
-- (modules/zones/loader.lua).
--   fc     load cannon, aim ceiling, fire cannon
--   cc     the pylon's color's spell, cast at the pylon (cc <target>: at that)
-- The pylon's color comes from its line in the room (a look, arriving):
--   A lilac crystal pylon stands several spans above your head, glowing faintly.
-- and changes during the epic. Each sighting wields the color's damage
-- type's weapon (dt, modules/eq.lua) there and then, fight or not (the
-- user, 2026-11-30: dt says so if it's already wielded); a new color also
-- sets cc and is said once. cc before any pylon is seen warns.
--   the cannon: arriving in its room says gt Cannon at <place> (below)
-- Cost: two contains triggers and a room.info handler (a flag) while
-- you're in the zone.
local util = require("lib.util")
local A = ...

local PYLON = {
  lilac    = { spell = "voice of god",    dt = "acid" },
  seafoam  = { spell = "finger of death", dt = "magic" },
  cerulean = { spell = "starburst",       dt = "bash" },
}

local color      -- the pylon's color, last seen

A.trigger.contains(" crystal pylon stands several spans above your head, glowing faintly.", function(_, ctx)
  local c = ctx.line:clean():match("(%a+) crystal pylon stands several spans above your head, glowing faintly%.$")
  local p = c and PYLON[c]
  if not p then return end
  rune.send("dt " .. p.dt)   -- every time: a weapon swapped by hand is put right
  if c == color then return end
  color = c
  util.say("[seaking] pylon " .. c .. ": cc = c '" .. p.spell .. "' pylon, dt " .. p.dt .. ".")
end, { name = "seaking_pylon" })

A.alias.exact("cc", function(args)
  local p = color and PYLON[color]
  if not p then util.warn("[seaking] cc: no pylon seen yet - look in its room."); return end
  args = util.trim(args or "")
  rune.send_raw("c '" .. p.spell .. "' " .. (args ~= "" and args or "pylon"))
end)
A.help("cc", "cc [target]", "cast at the pylon (or target): the attack for the pylon's color (set, with its dt, when the color is seen): lilac voice of god + dt acid, seafoam finger of death + dt magic, cerulean starburst + dt bash (seaking)")

-- The dome (the user, 2026-11-30): a ring of 8, 3 a side (bcc's shape),
-- clockwise from 12:00, and an alcove off each side's middle. Vnums from
-- map/aard.map's exits
local DOME = {
  [28380] = "n", [28382] = "ne", [28385] = "e", [28388] = "se",
  [28389] = "s", [28387] = "sw", [28383] = "w", [28381] = "nw",
  [28379] = "na", [28386] = "ea", [28390] = "sa", [28384] = "wa",
}

-- The cannon in the room you've just come to: gt "Cannon at <place>" - the
-- dome's name for it (n, ne ... na), the room's name anywhere else. Once
-- per arrival: a look in the same room doesn't say it again
local game = require("modules.game")
local cannon_said, cannon_room = false, nil
A.gmcp.on("room.info", function(d)
  local num = type(d) == "table" and tonumber(d.num)
  if num ~= cannon_room then cannon_room, cannon_said = num, false end
end, { name = "seaking_room" })
A.trigger.contains("A reverse spirit discombobulator cannon sort of contraption device is mounted on a rusted tripod.", function()
  if cannon_said then return end
  cannon_said = true
  local where = DOME[tonumber(game.room.num)] or game.room.name or "?"
  rune.send_raw("gt Cannon at " .. where)
end, { name = "seaking_cannon" })

A.alias.exact("fc", function() rune.send_raw("load cannon\naim ceiling\nfire cannon") end)
A.help("fc", "fc", "load cannon, aim ceiling, fire cannon (seaking)")
