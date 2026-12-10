-- Batch brewing and scribing (require("modules.batch")), after the
-- PotAndPapers MUSHclient plugin (AardMadrox's aardwolf-plugins). The
-- spells are your character's batch section, in
-- private/playerdata/characters/<name>/character.lua - the same on every subclass
-- (the game refuses one you can't make):
--   batch = {
--     brew   = { inco = "incomplete healing", ... },   short name -> spell
--     scribe = { inco = "incomplete healing", ... },
--   }
-- The blanks come out of your medkit and what's made goes back in
-- (medkit, medkit_id - the count).
--   batch                           the spells set, and the batch running
--   batch brew|scribe <short>[1-4] [n]
--                                   spells on each item (the digit, default
--                                   3); n made (successes - failures don't
--                                   count), or until no blanks are left
--   batch resume                    go on after sleeping: wake, su, then
--                                   the next spell once the spellups ran
--   batch stop                      end it now
-- First a hidden invdata of the medkit counts the blanks: n more than
-- there are is refused (and says how many more you need); none at all too.
-- Then, per blank: get it, hold it, cast the spell per times (each
-- "imbued" line one), then remove it and put it in the medkit. A fail
-- line counts it failed and starts the next. It ends when n are made, or
-- when the medkit has no blanks left (with n: fewer made than asked).
-- Mana: sleep only, no potions. Before a spell
-- costing more than you have (its cost from the mana a cast took, kept for
-- the session; not known yet: at "not enough mana"), it sleeps; over
-- WAKE_PCT (90%) of your max mana it waits, asleep, with an info pane
-- alert (BATCH) until you type batch resume - that wakes you, spells up
-- (su, modules/spellup/init.lua; its mana isn't counted), and goes on once the
-- game has run the spellups (no su set: straight on). Waking by hand doesn't go on
-- either: batch resume. Lost concentration: the same spell again (10 in a
-- row ends it). 12 s with no answer from the game: stalled, ended.
-- Each brew/scribe command answered with the tick 8 s or less away (lag): asleep
-- through the tick, awake at it, then on (NAP_SECS below).
-- Never in a fight: it won't start in one, and a fight ends the batch -
-- nothing more is sent (in a fight you're in an aggro area).
-- Quiet: the game's lines for all this are hidden; you see a line per item
-- made, and a summary at the end. A line not known is shown as it comes.
-- /debug batch: every line during a batch, and what each one did.
-- Holding the blank takes off what's in the off hand (seen live): invmon
-- says what came off and from where; at the end it goes back on (dual for
-- the off hand) - after a fight nothing is sent, so it's named instead.
-- Mana: every drop in GMCP mana while the batch runs, failed casts too,
-- except a drop that came with a change in your max (equipment) - the
-- summary gives it in all and per item made.
-- Game text - seen live:
--   You get an empty vial from a bag of medical supplies.
--   You do not see that in the bag of miscellaneous equipment.
--   You hold an empty vial in your hand.
--   You stop wielding <weapon> in your off-hand.
--   You have imbued a new spell to the potion.     (each spell; ~3 s apart)
--   You stop holding a potion of 3*incomplete healing.
--   You put a potion of 3*incomplete healing into a bag of medical supplies.
--   the finished item's keyword "potion incompletehealing" (the plugin's) works
-- From the plugin, not seen here yet (its scribe lines seen live by its
-- author; its brew lines it calls unchecked):
--   You have imbued a new spell to the scroll.
--   The magic enchantment has failed --- the scroll vanishes. / potion
--   <item> bursts into flames! / <item> explodes violently!
--   You lost your concentration while trying to scribe the new magic.
--   You don't have enough mana to scribe <spell>.
-- GUESSES, only hidden (so a wrong one just shows): the sleep, wake
-- and dual / wear replies - see HIDE below.
-- Cost: one exact alias; the triggers exist always but are off (Rune skips
-- them) except during a batch; the GMCP handlers (char.status, char.vitals,
-- comm.tick) exist only during one.
local util = require("client.util")
local colors = require("client.ui.colors")
local game = require("modules.core.game")       -- state, mana
local player = require("modules.core.player")   -- batch (brew, scribe), medkit
local inventory = require("modules.core.inventory")
local invmon = require("modules.core.invmon")   -- what holding the blank took off
local alerts = require("client.alerts")   -- slept enough: batch resume
local spellup = require("modules.spellup")   -- su at batch resume
local SU_WATCH = 300     -- seconds for batch resume's spellups to run
local ALERT = "BATCH"
local ALERT_SECS = 60    -- on the info pane this long
local help = require("client.help")
local dbg = require("client.debug").topic("batch", "batch brew / scribe: every line during a batch, and what it did")

local say, warn = util.say, util.warn

local KIND = {
  brew   = { verb = "brew",   blank = "empty vial",   blanks = "empty vials",   item = "potion" },
  scribe = { verb = "scribe", blank = "blank scroll", blanks = "blank scrolls", item = "scroll" },
}
local PER_DEFAULT, PER_MAX = 3, 4
local WATCH = 12         -- seconds: no answer by then, stalled
local MAX_RETRY = 10     -- lost concentration this many in a row: ended

local TAIL_MAX = 15      -- seconds after the end: its replies stop being waited for
local OFFHAND = 25       -- invmon's slot for the off hand: dual, not wear (modules/eq/init.lua)

local run                -- the batch, or nil
local watch = util.slot()
local nap = util.slot()   -- the tick nap's fallback (then_, below)
-- The GMCP handlers exist only while a batch runs (
-- nothing running generally): added at the start, removed at the end
-- (Rune runs a message's handlers from a copy, so one can go mid-message)
local GMCP = {}          -- { package, name, fn }, filled below
local gmcp_on            -- their handles while added
local function gmcp_add()
  if gmcp_on then return end
  gmcp_on = {}
  for _, g in ipairs(GMCP) do gmcp_on[#gmcp_on + 1] = rune.gmcp.on(g[1], g[3], { name = g[2] }) end
end
local function gmcp_remove()
  if not gmcp_on then return end
  for _, h in ipairs(gmcp_on) do h:remove() end
  gmcp_on = nil
end
-- After the end, the replies still on their way (the game answers a
-- command about every 3 s, seen): the last put, and one per
-- item put back. Hidden until they're in, or TAIL_MAX
local waiting            -- { put = true while the put's reply is due, back = replies due }, or nil
local tail = util.slot()
local G = util.group(true)

local function send(...) rune.send_raw(table.concat({ ... }, "\n")) end
local function log(s) if dbg.on then dbg.log(s) end end
local function pct(a, b) return b > 0 and math.floor(a * 100 / b + 0.5) or 0 end
local function name_of(r) return r.k.verb .. " " .. r.short .. r.per end

local function summary(r, why)
  if r.phase == "count" then warn("[batch] " .. name_of(r) .. " " .. why .. "."); return end
  local parts = { string.format("%d made of %d tried", r.made, r.tried) }
  if r.tried > 0 then parts[1] = parts[1] .. " (" .. pct(r.made, r.tried) .. "%)" end
  if r.tried > r.made then parts[#parts + 1] = (r.tried - r.made) .. " failed" end
  if r.mana > 0 then
    parts[#parts + 1] = util.commas(r.mana) .. " mana"
      .. (r.made > 0 and (", " .. util.commas(r.mana / r.made + 0.5) .. " per item made") or "")
  end
  if r.sleeps > 0 then parts[#parts + 1] = "slept " .. r.sleeps .. (r.sleeps == 1 and " time" or " times") end
  if r.naps > 0 then parts[#parts + 1] = "slept through " .. r.naps .. (r.naps == 1 and " tick" or " ticks") end
  local line = "[batch] " .. name_of(r) .. " " .. why .. ": " .. table.concat(parts, ", ") .. "."
  if why == "done" then say(line) else warn(line) end
  if r.spells > 0 and r.phase ~= "count" then
    warn("[batch] the " .. r.k.item .. " in your hand has " .. r.spells .. " of " .. r.per .. " spells on it.")
  end
end

-- What holding the blank took off (a weapon in the off hand): every item
-- invmon says came off during the batch, less the blanks themselves (a
-- held one comes off as the finished item, same id). Put back at the end -
-- but not after a fight (nothing is sent then): named, to do by hand
local function put_back(r, fight)
  local cmds, by_hand = {}, {}
  for id, loc in pairs(r.off) do
    if not r.held[id] then
      if fight or not loc or loc < 0 then by_hand[#by_hand + 1] = id
      elseif loc == OFFHAND then cmds[#cmds + 1] = "dual " .. id
      else cmds[#cmds + 1] = "wear " .. id end
    end
  end
  if cmds[1] then log("putting back: " .. table.concat(cmds, ", ")); rune.send_raw(table.concat(cmds, "\n")) end
  if by_hand[1] then
    warn("[batch] holding the blank took off item " .. table.concat(by_hand, ", ") .. " - put it back yourself.")
  end
  return #cmds
end

-- The triggers off once the batch is over and nothing is due
local function tail_check()
  if run or (waiting and (waiting.put or waiting.back > 0)) then return end
  waiting = nil
  tail.stop()
  G.set(false)
end

local function finish(why)
  local r = run
  if not r then return end
  run = nil
  watch.stop()
  nap.stop()
  gmcp_remove()   -- each checks run first: nothing for them after the end
  alerts.clear(ALERT)
  log("ended: " .. why)
  summary(r, why)
  waiting = { put = r.put_due, back = put_back(r, why:find("fight", 1, true)) }
  tail.start(TAIL_MAX, function()
    if waiting then log("stopped waiting for the replies") end
    waiting = { put = false, back = 0 }
    tail_check()
  end)
  tail_check()
end

local function arm(what)
  watch.start(WATCH, function()
    if run then finish("stalled (no answer to " .. what .. " in " .. WATCH .. " s)") end
  end)
end

-- What a spell costs, as seen this session: the drop in GMCP mana at a
-- cast (the largest seen - a tick in the same message only makes one look
-- smaller)
local known = { cost = {} }

-- Asleep until over WAKE_PCT of max mana (char.vitals), then paused: batch resume
local WAKE_PCT = 90
local function sleep()
  run.phase, run.after_sleep = "sleep", nil   -- resume casts (the blank's in hand)
  run.sleeps = run.sleeps + 1
  watch.stop()
  log("sleeping until over " .. WAKE_PCT .. "% mana")
  rune.send("sleep")   -- the sleep alias: regen ring on, off once up
end

local function pause(why)
  run.phase, run.slept = "paused", nil
  log("paused: " .. why)
  say("[batch] " .. name_of(run) .. " paused (" .. why .. ") - batch resume to go on.")
  alerts.alert("warn", ALERT_SECS, ALERT, name_of(run) .. ": " .. why .. " - batch resume")
end

-- The spell - or sleep first, when it costs more than you have
local function cast()
  local cost, m = known.cost[run.spell], game.mana
  if cost and m and m < cost then sleep(); return end
  run.phase = "cast"
  send(run.k.verb .. " '" .. run.spell .. "'")
  arm(run.k.verb)
end

local function next_blank()
  if run.target and run.made >= run.target then finish("done"); return end
  run.phase, run.spells = "get", 0
  send("get '" .. run.k.blank .. "' " .. run.medkit)
  arm("get")
end


-- One line per blank tried, made or failed (not per spell or retry): the
-- count made, of n when asked for -
-- "[batch] brew inco3 4/12: made (1 failed, 7 empty vials left)"
local function progress(ok)
  local line = string.format("[batch] %s %d%s: %s (%d failed, %d %s left)", name_of(run), run.made,
    run.target and ("/" .. run.target) or "", ok and "made" or "failed", run.tried - run.made,
    run.have - run.tried, run.k.blanks)
  if ok then say(line) else warn(line) end
end

-- Near the tick: a brew/scribe command answered (each spell, not each
-- item) with the tick NAP_SECS or less away - sleep
-- through it (more mana back), wake at comm.tick, then the next step: the
-- next spell, or the next blank. Not when nothing's left to make. No tick
-- by then (NAP_SECS past when it was due): awake and on all the same
local NAP_SECS = 8
local function nap_end()
  nap.stop()
  local go = run.after_nap
  run.after_nap = nil
  -- the next spell needs more mana than you have: asleep on, not a wake
  -- and a sleep again; batch resume runs go
  local cost, m = known.cost[run.spell], game.mana
  if cost and m and m < cost then
    run.phase, run.after_sleep, run.slept = "sleep", go, true
    run.sleeps = run.sleeps + 1
    log("tick: still short of mana - asleep until over " .. WAKE_PCT .. "% mana")
    return
  end
  log("tick: awake, on")
  rune.send("wake")   -- the wake alias: the regen ring off (modules/eq/init.lua)
  go()
end
local function then_(go)
  local t = game.tick()
  local more = go ~= next_blank or (not (run.target and run.made >= run.target) and run.tried < run.have)
  if not (t and t <= NAP_SECS and more and game.state ~= 8) then go(); return end
  run.phase, run.after_nap = "nap", go
  run.naps = run.naps + 1
  watch.stop()
  log("tick in " .. t .. " s: sleeping through it")
  rune.send("sleep")   -- the sleep alias (modules/eq/init.lua), as above
  local r = run
  nap.start(t + NAP_SECS, function() if run == r and r.phase == "nap" then nap_end() end end)
end
GMCP[#GMCP + 1] = { "comm.tick", "batch_tick", function()
  if run and run.phase == "nap" then nap_end() end
end }

local function made_one()
  local kw = "'" .. run.k.item .. " " .. run.spell:gsub("%s+", "") .. "'"
  send("remove " .. kw, "put " .. kw .. " " .. run.medkit)
  run.put_due = true
  run.made, run.tried, run.spells = run.made + 1, run.tried + 1, 0
  progress(true)
  then_(next_blank)
end

-- The triggers: on only during a batch --------------------------------

local function on(kind, pat, fn, name)
  G.add(kind, pat, function(m, ctx)
    if not run then return end
    local phase = run.phase
    local r = fn(m, ctx)
    if r ~= nil then log(name .. " (" .. phase .. "): " .. ctx.line:clean()) end
    return r
  end, { name = "batch_" .. name })
end

-- every line, for /debug batch - not the medkit count's rows, not blanks
G.add("starts", "", function(_, ctx)
  if not dbg.on or (run and run.phase == "count") then return end
  local raw = ctx.line:raw()
  if not util.blank(ctx.line:clean()) then dbg.log("line: " .. colors.show(raw)) end
end, { name = "batch_debug", priority = 1 })

-- the game's blank lines, while a batch runs or its replies come in (a
-- hidden reply's blank can come after a tag line, past util.hide's eater)
G.add("exact", "", function()
  if run or waiting then return false end
end, { name = "batch_blank" })

on("regex", "^You get .+ from .+\\.$", function(_, ctx)
  if run.phase ~= "get" then return end
  send("hold '" .. run.k.blank .. "'")
  cast()
  return util.hide(ctx)
end, "got")

on("regex", "^You do not see that in .+\\.$", function(_, ctx)
  if run.phase ~= "get" then return end
  finish("out of " .. run.k.blanks)
  return util.hide(ctx)
end, "none")

on("regex", "^You have imbued a new spell to the (?:scroll|potion)\\.", function(_, ctx)
  if run.phase ~= "cast" then return end
  run.retries = 0
  run.spells = run.spells + 1
  if run.spells < run.per then then_(cast) else made_one() end
  return util.hide(ctx)
end, "imbued")

local function failed(_, ctx)
  if run.phase ~= "cast" then return end
  run.retries, run.spells = 0, 0
  run.tried = run.tried + 1
  progress(false)
  then_(next_blank)
  return util.hide(ctx)
end
on("regex", "^The magic enchantment has failed --- the (?:scroll|potion) vanishes\\.$", failed, "failed")
on("regex", "^.+ bursts into flames!$", failed, "flames")
on("regex", "^.+ explodes violently!$", failed, "exploded")

on("regex", "^You lost your concentration while trying to (?:scribe|brew) the new magic\\.$", function(_, ctx)
  if run.phase ~= "cast" then return end
  run.retries = run.retries + 1
  if run.retries >= MAX_RETRY then finish("ended (lost concentration " .. MAX_RETRY .. " times in a row)")
  else then_(cast) end
  return util.hide(ctx)
end, "concentration")

on("regex", "^You don't have enough mana to (?:scribe|brew) .+\\.$", function(_, ctx)
  if run.phase ~= "cast" then return end
  -- at full mana already: sleeping won't help
  if game.mana and game.maxmana and game.mana >= game.maxmana then
    finish("ended (not enough mana even when full)")
  else sleep() end
  return util.hide(ctx)
end, "no_mana")

-- The game's replies, only hidden - while a batch runs and after, until
-- the last put's and the put back's are in. Seen live: hold,
-- stop holding, put, stop wielding (holding the blank takes the off-hand
-- weapon off), "You wield <weapon> in your off-hand." (dual). GUESSES (a
-- wrong one just shows): sleep, wake, wear
local PUT, BACK = "put", "back"   -- the replies waited for after the end
local HIDE = {
  { "^You hold .+ in your hands?\\.$" },
  { "^You stop (?:holding|wielding) .+\\.$" },
  { "^You put .+ into .+\\.$", PUT },
  { "^You (?:go to sleep|lie down and go to sleep)\\.$" },
  { "^You (?:wake|awaken)(?: and stand up)?\\.$" },
  { "^You (?:wield|wear) .+\\.$", BACK },
}
for i, h in ipairs(HIDE) do
  local due = h[2]
  G.add("regex", h[1], function(_, ctx)
    if not (run or waiting) then return end
    if dbg.on then dbg.log("hidden: " .. ctx.line:clean()) end
    if due == PUT then
      if run then run.put_due = nil elseif waiting then waiting.put = false end
    elseif due == BACK and waiting and waiting.back > 0 then
      waiting.back = waiting.back - 1
    end
    if waiting then tail_check() end
    return util.hide(ctx)
  end, { name = "batch_hide" .. i })
end

-- invmon: 1 came off (from slot), 2 put on
invmon.on(function(action, id, slot)
  if not run then return end
  if action == 1 then run.off[id] = slot
  elseif action == 2 then run.held[id] = true end
end)

-- GMCP: a fight ends it; mana for sleep
GMCP[#GMCP + 1] = { "char.status", "batch_status", function()
  if not run then return end
  if game.state == 8 then finish("abandoned (a fight)"); return end
  -- woken by hand while sleeping it off: paused, batch resume
  if run.phase == "sleep" and game.state ~= 9 and run.slept then pause("woken"); return end
  if run.phase == "sleep" and game.state == 9 then run.slept = true end
end }

GMCP[#GMCP + 1] = { "char.vitals", "batch_vitals", function()
  if not run then return end
  -- mana spent: every drop counts (only spells take mana here;
  -- sleep and ticks only add) - but not one where your max changed too:
  -- that's equipment (holding the blank took off a weapon: 11,400 counted
  -- for one potion). A tick in the same message as a spell
  -- hides part of that spell's cost
  local m, mx = game.mana, game.maxmana
  local counted = m and run.mana_last and m < run.mana_last and mx == run.max_last
    and run.phase ~= "spellup"   -- su's mana isn't the batch's
  if counted then
    run.mana = run.mana + (run.mana_last - m)
    -- the spell's cost: a drop while casting
    if run.phase == "cast" then
      known.cost[run.spell] = math.max(known.cost[run.spell] or 0, run.mana_last - m)
    end
  end
  if dbg.on and m ~= run.mana_last then
    dbg.log(string.format("mana %s/%s%s", tostring(m), tostring(mx),
      counted and (" - spent " .. (run.mana_last - m)) or (mx ~= run.max_last and " - max changed, not counted" or "")))
  end
  run.mana_last, run.max_last = m, mx
  if run.phase == "sleep" and run.slept and (game.mana or 0) * 100 > (game.maxmana or math.huge) * WAKE_PCT then
    pause("mana over " .. WAKE_PCT .. "%")
  end
end }

-- The command ---------------------------------------------------------

local function list_spells()
  local any = false
  for _, kind in ipairs({ "brew", "scribe" }) do
    local t = (player.get("batch") or {})[kind]
    if type(t) == "table" and next(t) then
      any = true
      local keys = {}
      for k in pairs(t) do keys[#keys + 1] = k end
      table.sort(keys)
      local out = {}
      for _, k in ipairs(keys) do out[#out + 1] = k .. " = " .. tostring(t[k]) end
      say("[batch] " .. kind .. ": " .. table.concat(out, ", "))
    end
  end
  if not any then say("[batch] no spells set - batch = { brew = { inco = \"incomplete healing\" } } (or scribe) in private/playerdata/characters/<name>/character.lua.") end
  if run then
    say(string.format("[batch] running: %s, %d made of %d tried, %s (%s).", name_of(run), run.made, run.tried,
      run.target and ((run.target - run.made) .. " to go")
        or ((run.have or 0) - run.tried .. " " .. run.k.blanks .. " left"), run.phase))
  end
end

local USAGE = "batch brew|scribe <short>[1-4] [n] - e.g. batch brew inco3 12; batch resume; batch stop"

local function start(kind, word, n)
  local k = KIND[kind]
  local short, digit = word:lower():match("^(%a+)(%d?)$")
  if not short then warn("[batch] " .. USAGE); return end
  local per = digit ~= "" and tonumber(digit) or PER_DEFAULT
  if per < 1 or per > PER_MAX then warn("[batch] 1 to " .. PER_MAX .. " spells on each " .. k.item .. "."); return end
  local spells = (player.get("batch") or {})[kind]
  local spell = type(spells) == "table" and spells[short]
  if type(spell) ~= "string" then
    warn("[batch] no " .. kind .. " spell \"" .. short .. "\" in your character's batch section - batch lists the ones set.")
    return
  end
  if run then warn("[batch] " .. name_of(run) .. " is running - batch stop first."); return end
  if game.state == 8 then warn("[batch] not in a fight."); return end
  if game.state == 9 then warn("[batch] you're asleep - wake first."); return end
  local medkit = player.get("medkit", "[batch] the blanks come from your medkit:")
  local id = medkit and player.get("medkit_id", "[batch] invdata needs the medkit's id:")
  if not (medkit and id) then return end   -- warned
  id = tostring(id)

  run = { kind = kind, k = k, short = short, spell = spell, per = per, medkit = medkit,
          made = 0, tried = 0, spells = 0, retries = 0, sleeps = 0, naps = 0, phase = "count",
          mana = 0, mana_last = game.mana, max_last = game.maxmana, off = {}, held = {} }
  local r = run
  tail.stop()
  waiting = nil
  G.set(true)
  gmcp_add()
  local asked = inventory.count(id, { k.blank }, function(counts)
    if run ~= r then return end   -- stopped or a fight meanwhile
    if not counts then finish("not started (no count of the medkit)"); return end
    local have = counts[k.blank]
    if have == 0 then finish("not started (no " .. k.blanks .. " in " .. medkit .. ")"); return end
    if n and n > have then
      finish(string.format("not started (only %d %s in %s - %d more needed)", have, k.blanks, medkit, n - have))
      return
    end
    r.target, r.have = n, have   -- target nil: until no blanks are left
    log(string.format("%s: %d %s, making %s", name_of(r), have, k.blanks, n or "until none left"))
    next_blank()
  end, "[batch]")
  if not asked then finish("not started (a medkit count is already out)") end
end

rune.alias.exact("batch", function(args)
  local a, b, c = util.trim(args):lower():match("^(%S*)%s*(%S*)%s*(%S*)$")
  if a == "" then list_spells(); return end
  if a == "resume" then
    if not run then say("[batch] no batch running."); return end
    if run.phase ~= "paused" and run.phase ~= "sleep" then say("[batch] " .. name_of(run) .. " isn't paused."); return end
    if game.state == 8 then warn("[batch] not in a fight."); return end
    alerts.clear(ALERT)
    run.slept = nil
    if game.state == 9 then rune.send("wake") end   -- the wake alias: the regen ring off
    local r = run
    r.phase = "spellup"
    watch.start(SU_WATCH, function()
      if run == r and r.phase == "spellup" then finish("stalled (su's spellups not done in " .. SU_WATCH .. " s)") end
    end)
    local after = r.after_sleep or cast   -- asleep from a nap: its next step (a new blank)
    r.after_sleep = nil
    local function go() if run == r and r.phase == "spellup" then after() end end
    if not spellup.su(nil, nil, go) then go() end
    return
  end
  if a == "stop" then
    if run then finish("stopped") else say("[batch] no batch running.") end
    return
  end
  if not KIND[a] or b == "" then warn("[batch] " .. USAGE); return end
  local n = nil
  if c ~= "" then
    n = tonumber(c)
    if not n or n < 1 or n ~= math.floor(n) then warn("[batch] " .. USAGE); return end
  end
  start(a, b, n)
end)

help.add("batch", "batch [brew|scribe <short>[1-4] [n] | resume | stop]",
  "brew or scribe from the medkit's blanks: the spells in your character's batch section, 1-4 on each (default 3), until n are made or no blanks are left; low on mana it sleeps, and over 90% mana waits for batch resume (wake, su, go on)")

return {}
