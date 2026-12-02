-- rh - rest and heal to above 95% HP (tt++ modules/rheal.tin), only in
-- your manor (zone manorville), and the regen ring around sleep (anywhere).
--   rh        put on the regen ring (from the eq bag), then each second:
--             cast your heal spell (modules/combat.lua's heal: the class
--             file's, default incomplete healing) while the tick (game.tick()) is
--             6 s or more away, sleep at 2, wake a second after the tick.
--             HP above 95%: the ring(s) it replaced go back on, the regen
--             ring back in the bag - unless the tick is under SLEEP_END
--             (15) s away: then it ends asleep, the regen ring on (waking
--             takes it off, as below)
--   rh stop   stop now - the regen ring stays on
--   sleep     the regen ring on, then sleep
-- Waking however you do (GMCP state leaving 9, asleep) with the regen ring
-- on and rh not running: it comes off, what it replaced goes back on (else
-- the wake ring), and it goes back in the bag. The rings are your
-- character's, in data/player.lua (modules/player.lua).
-- Driven by GMCP and invmon, no game text: a cast worked when char.vitals
-- shows HP going up within 5 s (HP only rises on a tick or a heal, and rh
-- never casts near a tick); mana down but HP not is a fizzle - cast again;
-- neither moving, or a fight, stops it. Out of mana (below what the last
-- cast cost): it stops and sleeps, the regen ring on. What the regen ring
-- replaced is kept in rune.store, so a /reload doesn't lose it.

local util = require("lib.util")
local game = require("modules.game")       -- HP, mana, state, the tick
local invmon = require("modules.invmon")   -- the regen ring on or off
local eq = require("modules.eq")           -- the eq bag
local combat = require("modules.combat")   -- the heal spell

local say, warn = util.say, util.warn

local player = require("modules.player")   -- the rings
local need = player.needs("modules.rheal", {
  regen_ring = "rh and sleep: worn for regeneration, then back in the eq bag",
  wake_ring = "rh: put on if what the regen ring replaced isn't known",
})
local KEY = "rheal_removed"

local state = "idle"         -- idle, ring, heal, sleep
local loop                   -- the 1 s timer while rh runs
local wake = util.slot()     -- a second after the tick, asleep: wake
local pending                -- a cast out: { at, hp, mana }
local next_at = 0            -- no cast before this
local cost                   -- mana the last cast took

local function hp_pct()
  return game.maxhp and game.maxhp > 0 and game.hp and game.hp * 100 / game.maxhp or 0
end

-- The ring --------------------------------------------------------------

local capture = false        -- what comes off now is what the regen ring replaced
local replaced = {}
do
  local ok, saved = pcall(rune.store.get, KEY)
  if ok and type(saved) == "table" then replaced = saved end
end
local function keep() pcall(rune.store.set, KEY, replaced) end

local wearing_cb             -- waiting for the regen ring to go on

invmon.on(function(action, id)
  local REGEN = need("regen_ring", true)
  if action == 1 and capture and id ~= REGEN then
    replaced[#replaced + 1] = id
    keep()
  elseif action == 2 and id == REGEN and wearing_cb then
    local cb = wearing_cb
    wearing_cb, capture = nil, false
    cb(true)
  end
end)

-- The regen ring on, then cb(ok). Already on: what it replaced is kept
local function regen_on(cb)
  local REGEN, bag = need("regen_ring"), eq.bag()
  if not (REGEN and bag) then cb(false); return end   -- it said why
  if invmon.where(REGEN) then cb(true); return end
  replaced, capture, wearing_cb = {}, true, cb
  keep()
  rune.timer.after(3, function()
    if wearing_cb == cb then wearing_cb, capture = nil, false; cb(false) end
  end)
  rune.send_raw("get " .. REGEN .. " " .. bag .. "\nwear " .. REGEN)
end

-- The regen ring off and in the bag, what it replaced back on
local function regen_off()
  local REGEN, bag = need("regen_ring"), eq.bag()
  if not (REGEN and bag) then return end   -- it said why
  local cmds = { "remove " .. REGEN }
  if #replaced == 0 then
    local wake = need("wake_ring")
    if wake then cmds[#cmds + 1] = "wear " .. wake end
  end
  for _, id in ipairs(replaced) do cmds[#cmds + 1] = "wear " .. id end
  cmds[#cmds + 1] = "put " .. REGEN .. " " .. bag
  replaced = {}
  keep()
  rune.send_raw(table.concat(cmds, "\n"))
end

-- rh --------------------------------------------------------------------
-- Only in your manor (the user, 2026-12-01: it has expedited healing) -
-- started there; walking out doesn't stop it
local MANOR = "manorville"

local last_state             -- GMCP state at the last char.status
local gmcp_remove            -- rh's GMCP handlers off (below)

local function stop()
  state, pending = "idle", nil
  gmcp_remove()
  if loop then loop:cancel(); loop = nil end
  wake.stop()
end

local function fail(why)
  stop()
  warn("[rh] stopped - " .. why .. ". The regen ring is still on.")
end

-- Done. The tick close: asleep for it, the regen ring still on (the user,
-- 2026-11-29); waking takes the ring off (rheal_woke, below)
local SLEEP_END = 15
local function finish()
  stop()
  local ticks = game.tick()
  if ticks and ticks < SLEEP_END and game.state ~= 8 then
    say(string.format("[rh] done - HP %d%%. Tick in %d s - sleeping with the regen ring on.", hp_pct(), ticks))
    rune.send_raw("sleep")
    return
  end
  regen_off()
  say(string.format("[rh] done - HP %d%%.", hp_pct()))
end

-- Out of mana: rh ends asleep, the regen ring on (the user, 2026-11-11 - it
-- used to stop awake). Waking takes the ring off (rheal_woke, below). Never
-- in a fight: second() stops rh there before any cast
local function cast()
  if cost and (game.mana or 0) < cost then
    stop()
    say("[rh] out of mana - sleeping with the regen ring on.")
    rune.send_raw("sleep")
    return
  end
  pending = { at = os.time(), hp = game.hp or 0, mana = game.mana or 0 }
  rune.send_raw("cast '" .. combat.heal() .. "'")
end

local function second()
  if state ~= "heal" then return end
  if game.state == 8 then fail("you're fighting"); return end
  local now = os.time()
  if pending then
    if now - pending.at < 5 then return end
    if (game.mana or 0) < pending.mana then   -- mana spent, no heal: a fizzle
      pending, next_at = nil, now
    else
      fail("no heal after the cast (out of mana?)")
      return
    end
  end
  if hp_pct() > 95 then finish(); return end
  local ticks = game.tick()
  if ticks and ticks <= 2 then
    state = "sleep"
    rune.send_raw("sleep")
    return
  end
  if (not ticks or ticks >= 6) and now >= next_at then cast() end
end

-- These two exist only while rh runs (the user, 2026-12-01: no handlers
-- running generally) - added at rh, removed by stop(); rheal_woke (below)
-- stays on always: sleep and wake work anywhere
local gmcp_on   -- their handles while rh runs
local GMCP = {}

-- A cast worked: HP went up. The spell lag comes after - 2 s more
GMCP[#GMCP + 1] = { "char.vitals", "rheal_vitals", function()
  if pending and (game.hp or 0) > pending.hp then
    local spent = pending.mana - (game.mana or pending.mana)
    if spent > 0 then cost = spent end
    pending, next_at = nil, os.time() + 2
  end
end }

-- Asleep at the tick: a second for its heal to count, then wake
GMCP[#GMCP + 1] = { "comm.tick", "rheal_tick", function()
  if state ~= "sleep" then return end
  wake.start(1, function()
    if state ~= "sleep" then return end
    last_state = nil   -- rh's own wake - not "you woke up" below
    rune.send_raw("wake")
    if hp_pct() > 95 then finish(); return end
    state, next_at = "heal", os.time() + 1
  end)
end }

local function gmcp_add()
  if gmcp_on then return end
  gmcp_on = {}
  for _, g in ipairs(GMCP) do gmcp_on[#gmcp_on + 1] = rune.gmcp.on(g[1], g[3], { name = g[2] }) end
end
function gmcp_remove()
  if not gmcp_on then return end
  for _, h in ipairs(gmcp_on) do h:remove() end
  gmcp_on = nil
end

-- Woke up with the regen ring on, rh not running
rune.gmcp.on("char.status", function()
  local s = game.state
  if last_state == 9 and s ~= 9 and state == "idle" then
    local REGEN = need("regen_ring", true)
    if not (REGEN and invmon.where(REGEN)) then last_state = s; return end
    regen_off()
    say("[rh] awake - regen ring off.")
  end
  last_state = s
end, { name = "rheal_woke" })

rune.alias.exact("rh", function(args)
  if util.trim(args) == "stop" then
    if state == "idle" then say("[rh] not running."); return end
    stop()
    say("[rh] stopped. The regen ring is still on.")
    return
  end
  if state ~= "idle" then warn("[rh] already running - rh stop to end it."); return end
  if game.state == 8 then warn("[rh] you're fighting - not starting."); return end
  if game.room.zone ~= MANOR then warn("[rh] only in your manor (expedited healing)."); return end
  state = "ring"
  gmcp_add()
  regen_on(function(ok)
    if state ~= "ring" then return end   -- rh stop meanwhile
    if not ok then fail("couldn't put on the regen ring"); return end
    state = "heal"
    say("[rh] healing to above 95%. rh stop to end.")
    loop = rune.timer.every(1, second)
    second()
  end)
end)

rune.alias.exact("sleep", function()
  regen_on(function() rune.send_raw("sleep") end)
end)

-- Help (lib/help.lua): /help
local help = require("lib.help")
help.add("rh", "rh [stop]", "in your manor: heal to above 95% HP: regen ring on, your heal spell between ticks, sleep through each tick; stop: now")
help.add("sleep", "sleep", "the regen ring on, then sleep (it comes off when you wake, unless rh is running)")
