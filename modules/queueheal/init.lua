-- h - your heal spell (your subclass's heal in
-- private/playerdata/classes.lua - default incomplete healing), held for the gap between
-- kills (require("modules.queueheal")). queueheal.spell() gives its name
-- (a private zone script can cast it too)
--   h [target]   defer cast '<spell>' [target] (modules/defer/init.lua): now
--                when not fighting, else in the gap after a kill, and again
--                in the next one if a mob engaged first. dq lists it,
--                defer pop drops it.
--                ac (modules/autocast/init.lua) casts nothing in a gap, so the heal goes
--                first

local player = require("modules.core.player")   -- the heal spell, per subclass
require("modules.defer")

local queueheal = {}

-- Your heal spell: the subclass section's heal, else incomplete healing
-- (a subclass not known yet, too)
function queueheal.spell()
  local C = player.class()
  return C and C.heal or "incomplete healing"
end

rune.alias.exact("h", function(args)
  return "defer cast '" .. queueheal.spell() .. "'" .. (args ~= "" and (" " .. args) or "")
end)

-- Help (client/help.lua): /help
local help = require("client.help")
help.add("h", "h [target]", "defer your heal spell (your subclass's heal in private/playerdata/classes.lua, default incomplete healing): now out of a fight, else in the gap after a kill; defer pop drops it")

return queueheal
