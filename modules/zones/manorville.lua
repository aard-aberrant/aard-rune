-- Manorville (your home's zone) - only while you're in it
-- (modules/zones/loader.lua). Nothing of it exists outside manorville.
--   restock          anywhere in manorville: count the medkit and your free
--                    space (weight); room for all that's missing (each
--                    item taken as 1 item and 1 weight): walk to each shop
--                    whose item is short, buy, and at the end put it all in
--                    the medkit, count again and say, then g home (travel's
--                    home routine). Not enough room: say how short, and walk
--                    to the first short item's shop to sell
--   restock check    count and say what would be bought, and the room
--   restock stop     stop (anything already sent still happens)
--   arriving home    the home chores (travel's T.home_chores: gulp, the
--                    bank), hidden - every arrival
--   rh [stop]        heal to above 95% HP (below)
--   prh [stop]       asleep through each tick, nothing else (below rh)
-- Your character's section of data/player.lua, read from the file at each
-- restock (not declared with modules/player.lua - /player doesn't list
-- these, and a /player set doesn't reach them):
--   medkit      the medkit's keyword (put all.<item> <medkit>)
--   medkit_id   its id (ident medkit) - invdata wants the id, not a
--               keyword (the user's log invdata-medkit.log, 2026-11-20)
--   restock     { { item = "201heal", name = "Better Heal Potion",
--               vnum = 52871, want = 60 }, ... } - the item keyword as the
--               shop and the medkit take it, its name as the medkit lists
--               it (optional), the shop's vnum, the count to keep
-- The count: a hidden "invdata <medkit_id>". The reply is {invdata <id>},
-- one row per item (id,flags,name,level,type,unique,wearloc,timer - no
-- stacks), {/invdata}. An item counts for an entry when its name, colors
-- removed, is the entry's name, any case - or, for an entry with no name,
-- holds its item word (fugu: "{::(Fugu)::}"). The keyword alone often isn't
-- in the name (201heal is "Better Heal Potion", seen live 2026-11-20).
-- The room: a hidden "weight" (the user's paste, 2026-11-22):
--   (a blank line)
--   Weight :  1065 of 1901
--   Items  :  1066 of 1187  (1074 real items)
-- free = the second number less the first, for each; the blank before it
-- hidden too. Weight can be negative (-517 of 1901, seen 2026-11-22). The room is the smaller free one.
-- Buying: "buy <n> <item>" at each shop, 2 s apart, then at the end
-- "put all.<item> <medkit>" for each (both seen to work, the user
-- 2026-11-20). "You can't carry any of those." within the 2 s stops the
-- restock where you are - what was bought stays in your inventory.
-- The walks leave this zone: while a restock runs, the script stays loaded
-- (A.keep at each zone change), and goes at the first change after.
-- Never in a fight (the user: no commands in combat): restock won't start,
-- and a fight on the way stops it - nothing more is sent. A shop not
-- reached in 120 s (a walk stopped short) stops it too.
-- Cost: nothing per line; GMCP room.info and char.status each run one test
-- while you're in manorville (or a restock runs). The row reader and the
-- weight reader exist only while their reply comes in.
local A = ...

local util = require("lib.util")
local colors = require("ui.colors")
local game = require("modules.game")       -- fighting
local player = require("modules.player")   -- your character's name
local M = require("modules.mapper")        -- where you are
local T = require("modules.travel")        -- the walks, g

local say, warn, hide = util.say, util.warn, util.hide

-- The manor ------------------------------------------------------------------
-- Your manor is one room: home (data/portals.lua's home_vnum). What only
-- happens there (the user, 2026-12-01):
--   the home chores - gulp, the bank - each time you arrive (the user,
--     2026-11-30: every arrival, however you came; typed home while
--     there: travel does them on "already in your home")
--   rh, prh - refused anywhere else; leaving the room while one runs ends
--     it as its stop does (manor_leave: a room.info handler, only while it
--     runs)
local MANOR = T.cfg.home_vnum
local function in_manor() return game.room.num == MANOR end
local function manor_leave(fn)
  return rune.gmcp.on("room.info", function()
    if not in_manor() then fn() end
  end, { name = "manor_leave" })
end
A.on_room(MANOR, T.home_chores)

-- rh: heal to above 95% HP (the user, 2026-12-01 - only here: the manor
-- has expedited healing). The regen ring on at the start (modules/eq.lua)
-- and on throughout; then each second:
--   1. over 95% HP: done - on into prh (below; the user, 2026-12-01), the
--      ring left on for it; HP, mana and moves already full: the ring off
--   2. the tick NAP (5) s or less away, or the last cast out of mana:
--      sleep (plain - the ring is on), wake 1 s after the tick, go on
--   3. else your heal (modules/combat.lua's heal), the next one once HP
--      has gone up (char.vitals) or CAST_WAIT (5) s have passed
--   rh stop   end it: awake, the ring off; asleep, off once you're up
-- Leaving the manor ends it as rh stop does (you can only walk out awake).
-- Out of mana: the drop a landed cast took, kept (cost) - below it, a nap
-- with no cast - and the game's refusal (GUESS, not seen: "You don't have
-- enough mana").
-- Cost: the 1 s timer and two GMCP handlers, only while rh runs.
local eq = require("modules.eq")
local combat = require("modules.combat")
local NAP, CAST_WAIT = 5, 5
local prh            -- prh's state while it runs (below rh); nil: not
local prh_start      -- prh's start (below): rh goes on into it
local rh             -- { loop, tick_h, vitals_h, out, cast } while running; nil: not
local cost           -- mana a landed cast took
local function hp_pct()
  return game.maxhp and game.maxhp > 0 and game.hp and game.hp * 100 / game.maxhp or 0
end

local function rh_end()
  local r = rh
  if not r then return end
  rh = nil
  r.loop:cancel(); r.vitals_h:remove(); r.tick_h:remove(); r.oom:remove(); r.room_h:remove()
  if r.wake then r.wake:cancel() end
end

local function rh_stop(why)
  if not rh then return end
  rh_end()
  if game.state ~= 9 then eq.regen_off() else eq.off_on_wake(true) end
  say("[rh] " .. why .. (game.state == 9 and " - the regen ring comes off when you're up." or "."))
end

local function nap(r)
  r.asleep = true
  rune.send_raw("sleep")
end

local function second()
  local r = rh
  if not r or r.asleep then return end
  if hp_pct() > 95 then
    rh_end()
    say(string.format("[rh] done - HP %d%%.", hp_pct()))
    if not prh_start() then eq.regen_off() end
    return
  end
  local t = game.tick()
  if (t and t <= NAP) or r.out or (cost and (game.mana or 0) < cost) then r.out = false; nap(r); return end
  local now = os.time()
  if r.cast and now - r.cast.at < CAST_WAIT then return end
  r.cast = { at = now, hp = game.hp or 0, mana = game.mana or 0 }
  rune.send_raw("cast '" .. combat.heal() .. "'")
end

A.alias.exact("rh", function(args)
  if util.trim(args) == "stop" then
    if not rh then say("[rh] not running."); return end
    rh_stop("stopped")
    return
  end
  if rh then warn("[rh] already running - rh stop to end it."); return end
  if prh then warn("[rh] prh is running - prh stop first."); return end
  if not in_manor() then warn("[rh] only in your manor."); return end
  eq.regen_on()
  eq.off_on_wake(false)   -- a sleep's watch given up: rh's own wakes keep the ring
  local r = {}
  rh = r
  r.room_h = manor_leave(function() rh_stop("ended - you left the manor") end)
  -- a cast landed: HP up - its cost kept, the next cast 2 s on (spell lag)
  r.vitals_h = rune.gmcp.on("char.vitals", function()
    local c = r.cast
    if c and (game.hp or 0) > c.hp then
      local spent = c.mana - (game.mana or c.mana)
      if spent > 0 then cost = spent end
      c.at = os.time() - CAST_WAIT + 2
      c.hp = math.huge   -- landed: no second count
    end
  end, { name = "rh_vitals" })
  -- asleep at the tick: awake 1 s after it, then on
  r.tick_h = rune.gmcp.on("comm.tick", function()
    if not r.asleep then return end
    r.wake = rune.timer.after(1, function()
      r.wake = nil
      if rh ~= r then return end
      r.asleep, r.cast = false, nil
      rune.send_raw("wake")
    end)
  end, { name = "rh_tick" })
  r.oom = rune.trigger.starts("You don't have enough mana", function()
    if rh == r then r.out = true end
  end, { name = "rh_no_mana" })
  r.loop = rune.timer.every(1, second)
  say("[rh] healing to above 95%. rh stop to end.")
  second()
end)
A.help("rh", "rh [stop]", "(in your manor) heal to above 95% HP: regen ring on, your heal spell, asleep through each tick (and when out of mana), awake 1 s after it; then on into prh")

-- prh: asleep from PRH_BEFORE (2) s before each tick to PRH_AFTER (1) s
-- after it, the rings as the sleep alias's (modules/eq.lua): the regen
-- ring on before each sleep and its watch started - it swaps the rings back
-- once you're up, so prh's wake is a plain wake and its end does nothing
-- to them; no casting (the user, 2026-12-01).
-- Ends when HP, mana and moves are all at least FULL (99.9) % (the user,
-- 2026-12-01 - the flux ring's bonus can put HP over 100%):
-- checked at the start and each time the next sleep is timed (awake, after
-- each tick's wake).
-- The sleep is timed from game.tick() (whole seconds); at each comm.tick,
-- asleep: awake PRH_AFTER s on, then the next sleep timed again.
--   prh stop   end it, asleep or awake as you are
-- Leaving the manor ends it. Not with rh running (each refuses the other).
-- Cost: one comm.tick handler and one timer, only while prh runs.
local PRH_BEFORE, PRH_AFTER = 2, 1

local function prh_end(why)
  local p = prh
  if not p then return end
  prh = nil
  p.tick_h:remove(); p.room_h:remove()
  if p.t then p.t:cancel() end
  say("[prh] " .. why .. ".")
end

-- the one timer: fn in secs, unless prh has ended or restarted by then
local function prh_at(p, secs, fn)
  if p.t then p.t:cancel() end
  p.t = rune.timer.after(secs, function()
    p.t = nil
    if prh == p then fn() end
  end)
end

local FULL = 99.9
local function pct(cur, max) return max and max > 0 and (cur or 0) * 100 / max or 0 end
local function full()
  return pct(game.hp, game.maxhp) >= FULL and pct(game.mana, game.maxmana) >= FULL
    and pct(game.moves, game.maxmoves) >= FULL
end

local function prh_sleep(p)
  p.asleep = true
  eq.regen_on()
  rune.send_raw("sleep")
  eq.off_on_wake(true)
end

local function prh_next(p)
  if full() then prh_end("done - HP, mana and moves full"); return end
  local t = game.tick()
  if not t then return end   -- no tick seen yet: the first comm.tick times it
  if t > PRH_BEFORE then
    prh_at(p, t - PRH_BEFORE, function() prh_sleep(p) end)
  elseif not p.asleep then
    prh_sleep(p)
  end
end

A.alias.exact("prh", function(args)
  if util.trim(args) == "stop" then
    if not prh then say("[prh] not running."); return end
    prh_end("stopped")
    return
  end
  if prh then warn("[prh] already running - prh stop to end it."); return end
  if rh then warn("[prh] rh is running - rh stop first."); return end
  if not in_manor() then warn("[prh] only in your manor."); return end
  prh_start()
end)

-- true: started; false: HP, mana and moves already full
function prh_start()
  if full() then say("[prh] HP, mana and moves already full."); return false end
  local p = {}
  prh = p
  p.room_h = manor_leave(function() prh_end("ended - you left the manor") end)
  p.tick_h = rune.gmcp.on("comm.tick", function()
    if p.asleep then
      prh_at(p, PRH_AFTER, function()
        p.asleep = false
        rune.send_raw("wake")
        prh_next(p)
      end)
    else
      prh_next(p)
    end
  end, { name = "prh_tick" })
  say("[prh] asleep " .. PRH_BEFORE .. " s before each tick, awake " .. PRH_AFTER .. " s after. prh stop to end.")
  prh_next(p)
  return true
end
A.help("prh", "prh [stop]", "(in your manor) asleep 2 s before each tick, awake 1 s after it until HP, mana and moves are all at least 99.9% - the rings swapped as sleep's each time, no casting")

-- Your section of data/player.lua, read now; nil after a warning
local function section()
  local data = util.load_data(rune.config_dir .. "/data/player.lua")
  local n = player.name()
  local s = data and n and data[n]
  if type(s) ~= "table" then warn("[restock] no section for " .. tostring(n) .. " in data/player.lua."); return nil end
  return s
end

-- Counting the medkit --------------------------------------------------

local on_count        -- cb(counts) waiting for the reply
local names, words, counts   -- exact name -> item word; item words with no name;
                             -- item word -> count, filling
local row_line        -- the row reader: exists only inside a reply
local no_reply = util.slot()

local function row_off() if row_line then row_line:remove(); row_line = nil end end

local function row_on()
  row_off()
  row_line = rune.trigger.starts("", function(_, ctx)
    local clean = ctx.line:clean()
    if clean == "{/invdata}" then
      row_off()
      no_reply.stop()
      local cb = on_count
      on_count = nil
      if cb then cb(counts) end
      return hide(ctx)
    end
    local rest = clean:match("^%d+,[^,]*,(.*)$")
    if not rest then return end
    -- the name may hold commas: it runs up to the last five numbers
    local name = rest:match("^(.-),%-?%d+,%-?%d+,%-?%d+,%-?%d+,%-?%d+$")
    if name then
      name = util.trim(colors.uncolor(name)):lower()
      local item = names[name]   -- an entry's exact name first
      if not item then
        for _, w in ipairs(words) do
          if name:find(w, 1, true) then item = w; break end
        end
      end
      if item then counts[item] = counts[item] + 1 end
    end
    return false
  end, { name = "restock_row", priority = 5 })
end

-- Count the items of `list` (restock entries) in medkit `id`; cb(counts)
local function count(id, list, cb)
  names, words, counts = {}, {}, {}
  for _, e in ipairs(list) do
    if e.name then names[e.name] = e.item else words[#words + 1] = e.item end
    counts[e.item] = 0
  end
  on_count = cb
  util.await("exact", "{invdata " .. id .. "}", function(_, ctx)
    if on_count then row_on() end
    return hide(ctx)
  end, "restock_invdata", 10)
  no_reply.start(10, function()
    if on_count then on_count = nil; row_off(); warn("[restock] no reply to invdata " .. id .. " - is medkit_id right?") end
  end)
  rune.send_raw("invdata " .. id)
end

-- Your free space -------------------------------------------------------

local on_room         -- cb(items_free, weight_free) waiting for weight's reply
local room_line       -- its reader: exists only while the reply is out
local weight_free     -- read from the Weight line, until the Items line
local no_room_reply = util.slot()

local function room_off() if room_line then room_line:remove(); room_line = nil end end

local function room_left(cb)
  on_room, weight_free = cb, nil
  room_off()
  room_line = rune.trigger.starts("", function(_, ctx)
    local c = ctx.line:clean()
    if not weight_free then
      if util.blank(c) then return false end   -- the reply's blank line before it
      local w, wmax = c:match("^Weight%s*:%s*(%-?%d+) of (%-?%d+)")
      if not w then return end
      weight_free = tonumber(wmax) - tonumber(w)
      return false
    end
    local i, imax = c:match("^Items%s*:%s*(%-?%d+) of (%-?%d+)")
    if not i then return end
    room_off()
    no_room_reply.stop()
    local f = on_room
    on_room = nil
    if f then f(tonumber(imax) - tonumber(i), weight_free) end
    return hide(ctx)
  end, { name = "restock_weight", priority = 5 })
  no_room_reply.start(10, function()
    if on_room then on_room = nil; room_off(); warn("[restock] no reply to weight - stopped.") end
  end)
  rune.send_raw("weight")
end

-- The run --------------------------------------------------------------

local legs    -- { { item, vnum, n } ... } still to do; nil: no restock running
local leg     -- the one being walked to
local run     -- { kit, id, list } of the run
local arrive = util.slot()
local bought = util.slot()   -- the 2 s after a buy (buy, below)

local function stop(why)
  if not legs then return end
  legs, leg = nil, nil
  arrive.stop(); bought.stop()
  if why then warn("[restock] " .. why .. " - stopped.") end
end

local function report(list, got, prefix)
  local parts = {}
  for _, e in ipairs(list) do parts[#parts + 1] = string.format("%s %d/%d", e.item, got[e.item] or 0, e.want) end
  say("[restock] " .. prefix .. table.concat(parts, ", ") .. ".")
end

local next_leg

-- The buy, then 2 s for the game's refusal ("You can't carry any of
-- those.", seen live 2026-11-20): it stops the restock where you are -
-- no next shop, no put, no g. No refusal: the next shop
local function buy()
  if game.state == 8 then stop("you're fighting at the " .. leg.item .. " shop"); return end
  arrive.stop()
  local l = leg
  l.bought = true   -- another room.info here mustn't buy again
  rune.send_raw("buy " .. l.n .. " " .. l.item)
  util.await("exact", "You can't carry any of those.", function()
    if leg == l then stop("you can't carry the " .. l.item .. " - none bought") end
  end, "restock_refused", 2)
  bought.start(2, function()
    if leg ~= l then return end
    leg = nil
    next_leg()
  end)
end

function next_leg()
  leg = table.remove(legs, 1)
  if not leg then
    legs = nil
    local r = run
    -- everything bought: into the medkit, each item once
    local seen = {}
    for _, t in ipairs(r.todo) do
      if not seen[t.item] then seen[t.item] = true; rune.send_raw("put all." .. t.item .. " " .. r.kit) end
    end
    -- the count first (its reply before home's lines), then g home
    count(r.id, r.list, function(got)
      report(r.list, got, "done: ")
      if game.state == 8 then warn("[restock] you're fighting - not going home."); return end
      T.home()
    end)
    return
  end
  if M.here == leg.vnum then buy(); return end
  if not (M.here and T.search(M.here, function(x) return x == leg.vnum end)) then
    stop("no route to the " .. leg.item .. " shop (" .. leg.vnum .. ")")
    return
  end
  T.go_vnum(leg.vnum, "the " .. leg.item .. " shop")
  arrive.start(120, function() stop("the " .. leg.item .. " shop (" .. leg.vnum .. ") not reached in 120 s") end)
end

A.gmcp.on("room.info", function()
  if leg and not leg.bought and M.here == leg.vnum then buy() end
end, { name = "restock_arrive" })

A.gmcp.on("char.status", function()
  if legs and game.state == 8 then stop("you're fighting") end
end, { name = "restock_fight" })

-- leaving manorville mid-restock: stay till it's done; else nothing left over
A.on_unload(function()
  rh_stop("ended - you left the manor")
  prh_end("ended - you left the manor")
  if legs or on_count or on_room then A.keep(); return end
  arrive.stop(); bought.stop(); no_reply.stop(); row_off(); no_room_reply.stop(); room_off()
end)

-- What restock needs from your section, checked: kit, id, list - or nil
local function settings()
  local s = section()
  if not s then return nil end
  local kit, id, list = s.medkit, s.medkit_id, s.restock
  if type(kit) ~= "string" or kit == "" then warn("[restock] data/player.lua: medkit (the medkit's keyword) is missing."); return nil end
  if not tostring(id or ""):match("^%d+$") then warn("[restock] data/player.lua: medkit_id (ident medkit's Id) is missing."); return nil end
  if type(list) ~= "table" or #list == 0 then warn("[restock] data/player.lua: restock should be a list of { item, vnum, want }."); return nil end
  local out = {}
  for i, e in ipairs(list) do
    if type(e) ~= "table" or type(e.item) ~= "string" or not tonumber(e.vnum) or not tonumber(e.want) then
      warn("[restock] data/player.lua: restock entry " .. i .. " needs item (a word), vnum and want.")
      return nil
    end
    if e.name ~= nil and type(e.name) ~= "string" then
      warn("[restock] data/player.lua: restock entry " .. i .. "'s name should be text (the item's name in the medkit).")
      return nil
    end
    out[i] = { item = e.item:lower(), name = e.name and util.trim(e.name):lower(),
               vnum = tonumber(e.vnum), want = tonumber(e.want) }
  end
  return kit, tostring(id), out
end

A.alias.exact("restock", function(args)
  local what = util.trim(args)
  if what == "stop" then
    if not legs then say("[restock] nothing running."); return end
    stop(); say("[restock] stopped.")
    return
  end
  if what ~= "" and what ~= "check" then warn("[restock] restock [check | stop]"); return end
  if legs or on_count or on_room then warn("[restock] already running - restock stop first."); return end
  if what == "" and game.state == 8 then warn("[restock] not while fighting."); return end
  local kit, id, list = settings()
  if not kit then return end
  count(id, list, function(got)
    local todo, plan, total = {}, {}, 0
    for _, e in ipairs(list) do
      local n = e.want - (got[e.item] or 0)
      if n > 0 then
        todo[#todo + 1] = { item = e.item, vnum = e.vnum, n = n }
        plan[#plan + 1] = "buy " .. n .. " " .. e.item .. " at " .. e.vnum
        total = total + n
      end
    end
    report(list, got, "medkit: ")
    if #todo == 0 then say("[restock] nothing to buy."); return end
    say("[restock] " .. table.concat(plan, "; ") .. (what == "check" and " (check only)." or "."))
    -- each item taken as 1 item and 1 weight
    room_left(function(items_free, weight_free)
      local room = math.min(items_free, weight_free)
      local free = string.format("room for %d items, %d weight", items_free, weight_free)
      if total > room then
        warn(string.format("[restock] %d to buy, %s - free %d more%s.", total, free, total - room,
          what == "check" and "" or ", then restock again"))
        if what == "check" then return end
        if game.state == 8 then warn("[restock] you're fighting - not going to the shop."); return end
        local shop = todo[1].vnum
        if M.here == shop then say("[restock] you're at the shop (" .. shop .. ") - sell here."); return end
        say("[restock] going to the shop (" .. shop .. ") to sell.")
        T.go_vnum(shop, "the shop")
        return
      end
      say(string.format("[restock] %d to buy, %s - enough.", total, free))
      if what == "check" then return end
      if game.state == 8 then warn("[restock] you're fighting - not started."); return end
      local all = {}   -- the legs are used up as they go; the puts need them all
      for k, t in ipairs(todo) do all[k] = t end
      legs, run = todo, { kit = kit, id = id, list = list, todo = all }
      next_leg()
    end)
  end)
end)
A.help("restock", "restock [check | stop]",
  "(in manorville) top the medkit up to data/player.lua's restock counts: check your room (weight), walk to each short item's shop, buy, put it all away, g home - not enough room: go to the shop to sell; check: only count")
