-- h - your heal spell (your subclass's heal in
-- private/playerdata/classes.lua - default incomplete healing), held for the gap between
-- kills (require("modules.queueheal")). queueheal.spell() gives its name
-- (a private zone script can cast it too)
--   h [target]   not fighting: cast now. Fighting: queued, and sent at the
--                first GMCP char.status that isn't fighting - the gap after
--                a kill (more mobs may still be on you, so not a death line).
--                ac (modules/autocast/init.lua) casts nothing in a gap, so the heal goes
--                first. h again replaces a queued one
--   h stop       drop a queued one
-- If the next mob engaged before the heal ran, the game refuses: "You can't
-- concentrate enough to cast '<spell>'." (game text, like
-- autocast's - matched only between our send and 5 s after). While still
-- fighting, it's queued again for the next gap; a refusal for any other
-- reason isn't, so it can't send over and over. A /reload drops a queued one.

local util = require("client.util")
local game = require("modules.core.game")   -- fighting or not
local player = require("modules.core.player")   -- the heal spell, per subclass

local queueheal = {}

-- Your heal spell: the subclass section's heal, else incomplete healing
-- (a subclass not known yet, too)
function queueheal.spell()
  local C = player.class()
  return C and C.heal or "incomplete healing"
end

local say, trim = util.say, util.trim

local arg            -- the target, "" for none
local KEY = "h"      -- game.defer's

local on_refused   -- below

local function cast()
  -- a cast replaces the last one's wait (util.await, by name)
  local spell = queueheal.spell()
  util.await("exact", "You can't concentrate enough to cast '" .. spell .. "'.", function()
    on_refused()
  end, "heal_refused", 5)
  rune.send_raw("cast '" .. spell .. "'" .. (arg ~= "" and (" " .. arg) or ""))
end

local function dropped() say("[h] disconnected - queued heal dropped.") end

-- The refusal (a one-off trigger, util.await, from the cast for 5 s)
function on_refused()
  if game.state == 8 then
    game.defer(KEY, cast, false, dropped)
    say("[h] refused - a mob engaged first. Queued for the next gap.")
  end
end

rune.alias.exact("h", function(args)
  args = trim(args)
  if args == "stop" then
    if not game.defer_cancel(KEY) then say("[h] nothing queued."); return end
    say("[h] queued heal dropped.")
    return
  end
  arg = args
  if game.defer(KEY, cast, false, dropped) then
    say("[h] " .. queueheal.spell() .. " queued for the next gap between kills (h stop drops it).")
  end
end)

-- Help (client/help.lua): /help
local help = require("client.help")
help.add("h", "h [target | stop]", "your heal spell (your subclass's heal in private/playerdata/classes.lua, default incomplete healing): now out of a fight, else queued for the gap after a kill; stop drops a queued one")

return queueheal
