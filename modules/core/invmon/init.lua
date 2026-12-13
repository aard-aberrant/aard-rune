-- What you're wearing (require("modules.core.invmon")), kept current from
-- the game's invmon tag, and the hidden eqdata request that reads it whole.
-- "{invmon}<action>,<id>,<container>,<location>" -
-- the wear location is the fourth (seen live: "1,<id>,-1,25" off
-- the off hand, "2,<id>,-1,26" held; it read the third, -1, until then).
-- Action 2 is an item put on (at that wear location), 1 one taken off; the
-- others (inventory and containers) aren't used. modules/core/tags/init.lua hides the lines.
--   invmon.worn            id (string) -> wear location
--   invmon.where(id)       its wear location, or nil
--   invmon.on(fn)          fn(action, id, loc) for every invmon line
--   invmon.eqdata(cb, who) a hidden eqdata: cb(worn), worn = id -> { name,
--                          loc }; false if one is out already (who: the
--                          warning's start when no reply comes)
--   invmon.check()         reread what's worn from a hidden eqdata - at each
--                          login (after a /reload nothing is known until
--                          then), and for others (the idle warning, a
--                          zone script's chores); false if one is out
-- The eqdata reply is {eqdata}, one row per item (id,flags,name,level,
-- type,unique,wearloc,...), {/eqdata}, read by util.block (hidden).

local util = require("client.util")
local colors = require("client.ui.colors")
local game = require("modules.core.game")   -- login
local tags = require("modules.core.tags")   -- the invmon tag

local invmon = { worn = {} }
local listeners = {}

function invmon.on(fn) listeners[#listeners + 1] = fn end


-- The location an id is worn at, or nil
function invmon.where(id) return invmon.worn[tostring(id)] end

tags.on("invmon", function(rest)
  local action, id, loc = rest:match("^(%d+),(%d+),%-?%d+,(%-?%d+)")
  if not action then return end
  action, loc = tonumber(action), tonumber(loc)
  if action == 2 then invmon.worn[id] = loc
  elseif action == 1 then invmon.worn[id] = nil end
  for _, fn in ipairs(listeners) do fn(action, id, loc) end
end)

-- eqdata, hidden: a row is id,flags,name,level,type,unique,wearloc,... - the
-- name may hold commas, so it runs up to the first four numbers after it
local ask_eqdata = util.block("eqdata")
function invmon.eqdata(cb, who)
  local worn = {}
  return ask_eqdata("eqdata", function(clean)
    local id, rest = clean:match("^(%d+),(.*)$")
    if not id then return end
    local name, loc = (rest .. ","):match("^[^,]*,(.-),%-?%d+,%-?%d+,%-?%d+,(%-?%d+),")
    worn[id] = { name = name and util.trim(colors.uncolor(name)), loc = tonumber(loc) }
  end, function(ok) if ok then cb(worn) end end, who)
end

function invmon.check()
  return invmon.eqdata(function(now)
    local worn = {}
    for id, it in pairs(now) do if it.loc then worn[id] = it.loc end end
    invmon.worn = worn
  end, "[invmon] checking what's worn:")
end
game.on_login(invmon.check)

-- The invmon tags on, at each login and /reload (after the fight, when in
-- one). "invmon" toggles (the game's help): sent once, and again when its
-- reply says that turned them off. Both replies hidden (seen live)
-- Cost: at login, one or two sends and two one-off triggers
local OFF = "You will no longer see inventory update tags."
local ON = "You will now see inventory update tags."
game.on_login(function()
  game.defer("invmon_on", function()
    util.await("starts", ON, function(_, ctx) return util.hide(ctx) end, "invmon_on")
    util.await("starts", OFF, function(_, ctx)
      rune.send_raw("invmon")
      return util.hide(ctx)
    end, "invmon_off")
    rune.send_raw("invmon")
  end)
end)

return invmon
