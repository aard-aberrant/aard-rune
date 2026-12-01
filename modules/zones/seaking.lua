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
-- Cost: one contains trigger while you're in the zone.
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

A.alias.exact("fc", function() rune.send_raw("load cannon\naim ceiling\nfire cannon") end)
A.help("fc", "fc", "load cannon, aim ceiling, fire cannon (seaking)")
