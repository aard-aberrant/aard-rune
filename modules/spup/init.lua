-- Hosting spellups.
--   spup on       a session: walk to your spup room, su + vis, gossip on,
--                 announce, then everyone who smiles at you is queued once
--                 and done in turn. Last call
--                 after 2 minutes, done 30 s after that (each once nobody is
--                 waiting), 10 s later gossip back off if spup turned it on,
--                 then g (home). A walk that never arrives, or
--                 spup off before the announcement, leaves you where you are
--   spup off      end now: the queue is cleared, the one being done is
--                 finished, then the done gossip
--   spup resume   carry on after a pause for low mana
--   spup          the phase, who's waiting, about how long until it's over
--   spup test [off]  test mode, on at every load: the three gossips are
--                 not sent, only shown in the comms pane as a real one
--                 would look (the channel is still toggled)
--   spup blacklist [add|remove <name>]
--                 names never queued (alone: the list). A smile from one is
--                 said here once a session, nothing is sent. Adding someone
--                 takes them off the queue; one being done is finished
--   spn           spellup next: a fresh look; sitting: cast cancel (at most
--                 CANCEL_MAX, until one of its three ending lines); then
--                 spellup <name> and smile <name>
--   spq [clear]   the queue, or empty it
-- Mana (GMCP): spup on needs more than START_MANA % - else nothing starts.
-- Before each person, more than EACH_MANA %: at or under it the session
-- pauses, the queue kept; quaff yourself, then spup resume (still low:
-- paused again).
-- Then su + vis (so you're up yourself).
-- Game text, all of it (cancel's "The magic on X cannot be cancelled."
-- confirmed live). Each reader exists only while it's
-- waiting - added, then removed:
--   <Name> smiles at you.                        queued (session only)
--   {roomchars} ... <Name> ... is sitting here. {/roomchars}   spn's look
--   <Name> is not affected by any spells.        cancel's three ends
--   The magic on <Name> cannot be cancelled.
--   <Name> is not affected by anything that can be cancelled.
--   Turning ON/OFF the gossip channel.           gossip's toggle (hidden),
--   You can also turn off a channel temporarily...  after OFF (hidden)
-- The greeting goes by the game's clock, US Eastern - taken as EST (UTC-5)
-- all year: morning 2-12, afternoon 12-18, else evening.
-- The room and how the gossips name it are your character's spup section
-- (modules/core/player), read at each spup on:
--   spup = { room = 12345, where = "the @r-=Clan=-@c clan hall (n u from recall)" }
-- where: in the game's color codes; $C (back to the reader's gossip color)
-- after it either way. Use $C inside it too, not a color, to go back to
-- the gossip's own color.
-- The blacklist is private/moduledata/spup/blacklist.lua (every
-- character's), read at load and written at each change - the folder is
-- yours to make; without it, or with a broken file, spup doesn't load.
-- These gossips are the only channel messages a script here sends - only
-- because you typed spup on.
local util = require("client.util")
local colors = require("client.ui.colors")
local game = require("modules.core.game")      -- name, mana, room
local tags = require("modules.core.tags")      -- spn's look: the room's people
local travel = require("modules.travel")   -- the walk there
local spellup = require("modules.spellup")   -- su
local player = require("modules.core.player")   -- spup = { room, where }

local say, warn, trim = util.say, util.warn, util.trim

local CANCEL_MAX = 5
local START_MANA = 60        -- mana %: more than this to start
local EACH_MANA = 30         -- and before each person

-- The blacklist: a set (lowercase name -> true). Before anything registers
local DIR = util.moduledata("spup")
local FILE = DIR .. "/blacklist.lua"
local blacklist = {}
for _, n in ipairs(util.own_data(FILE, "[spup]", { "spup", "spn", "spq" })) do
  if type(n) == "string" then blacklist[n:lower()] = true end
end
local function blacklisted()   -- the names, sorted
  local out = {}
  for n in pairs(blacklist) do out[#out + 1] = n end
  table.sort(out)
  return out
end
local function save_blacklist()
  local names = blacklisted()
  for i, n in ipairs(names) do names[i] = string.format("%q", n) end
  return util.write_file(FILE, function(fh)
    return fh:write("-- spup's blacklist (spup blacklist add|remove <name>)\nreturn { ", table.concat(names, ", "), " }\n")
  end, "[spup]")
end
local told = {}   -- blacklisted names whose smile was said this session

local test = true
local queue, cur = {}, nil   -- names in arrival order; the one being done
local S = { on = false, phase = nil, paused = false,
            gos_changed = false, tod = "day", due = 0 }
-- phase: walk, gossip, run, last, ending

local function me() return game.name or "me" end
local function mana_pct()
  if not (game.mana and game.maxmana and game.maxmana > 0) then return 100 end
  return game.mana * 100 / game.maxmana
end

-- A gossip, with Aardwolf's color codes (colors.aard: bright yellow,
-- bright green, dark red, and $C, back to the channel's color as each
-- reader has set it).
-- Test mode: not sent; shown in the comms pane through the comms module's
-- own path (time stamp, /copy comms, an open /log), as close as can be to
-- the real one. Two guesses, neither seen in a raw gossip: the game's
-- frame (TEST_FRAME) and your gossip color (TEST_CHAN: cyan, what this
-- code used for gossip's own color before $C). A real gossip seen with
-- /debug gmcp comm.channel would settle both. A short note in the main
-- output says it wasn't sent. Cost: one comms line per test gossip
local A = colors.aard
local comms = require("modules.comms")   -- test mode: the comms pane
local TEST_FRAME, TEST_CHAN = "You gossip '%s'", "@c"
local TEST_TAG = "@RTEST "   -- in front of each test line, bright red: not a real gossip
local function gossip(msg)
  if not test then rune.send_raw("gossip " .. msg); return end
  local shown = TEST_FRAME:format((msg:gsub("%$C", TEST_CHAN)))
  say("[spup test] gossip not sent: shown in the comms pane.")
  comms.show(colors.aard_ansi(TEST_TAG .. TEST_CHAN .. shown))
end

-- A session timer: cancelled when the session ends (or a new one starts)
local session_timers = {}
local function later(secs, fn)
  local h
  h = rune.timer.after(secs, function() session_timers[h] = nil; fn() end)
  session_timers[h] = true
end
local function cancel_session_timers()
  for h in pairs(session_timers) do h:cancel() end
  session_timers = {}
end

-- A temporary catch-all: fn(clean, ctx) sees every line until stop()
local function reader(fn, name)
  local t
  t = rune.trigger.starts("", function(_, ctx) return fn(ctx.line:clean(), ctx) end,
    { name = name, priority = 5 })
  return function() if t then t:remove(); t = nil end end
end

local drain   -- below

-- The queue ---------------------------------------------------------------

local function queued(name)
  for _, n in ipairs(queue) do if n == name then return true end end
  return false
end

local smile_trig
local function smiles(on)
  if on and not smile_trig then
    smile_trig = rune.trigger.contains(" smiles at you.", function(_, ctx)
      local name = ctx.line:clean():match("^(%a+) smiles at you%.$")
      if not name or name == cur or queued(name) then return end
      if blacklist[name:lower()] then
        if not told[name] then
          told[name] = true
          say("[spup] " .. name .. " smiled: blacklisted, not queued.")
        end
        return
      end
      queue[#queue + 1] = name
      say("[spup] " .. name .. " queued - " .. #queue .. " waiting.")
      drain()
    end, { name = "spup_smile" })
  elseif not on and smile_trig then
    smile_trig:remove(); smile_trig = nil
  end
end

rune.alias.exact("spq", function(args)
  if trim(args) == "clear" then
    queue = {}
    say("[spup] queue cleared.")
    return
  end
  if #queue == 0 then say("[spup] nobody queued."); return end
  say("[spup] queue:")
  for i, n in ipairs(queue) do rune.echo("  " .. i .. ". " .. n) end
end)

local function cap(name) return name:sub(1, 1):upper() .. name:sub(2) end
local function blacklist_cmd(verb, who)
  if verb == "" then
    local names = blacklisted()
    for i, n in ipairs(names) do names[i] = cap(n) end
    say("[spup] blacklist: " .. (names[1] and table.concat(names, ", ") or "nobody") .. ".")
    return
  end
  local name = who:match("^%a+$")
  if not name or (verb ~= "add" and verb ~= "remove") then
    warn("[spup] spup blacklist [add|remove <name>]")
    return
  end
  name = name:lower()
  local adding, shown = verb == "add", cap(name)
  if adding == (blacklist[name] == true) then
    say("[spup] " .. shown .. (adding and " is already" or " isn't") .. " on the blacklist.")
    return
  end
  blacklist[name] = adding or nil
  local note = save_blacklist() and "." or " until /reload: not saved."
  if not adding then say("[spup] " .. shown .. " is off the blacklist" .. note); return end
  say("[spup] " .. shown .. " is on the blacklist" .. note)
  for i = #queue, 1, -1 do
    if queue[i]:lower() == name then
      table.remove(queue, i)
      say("[spup] " .. shown .. " taken off the queue - " .. #queue .. " waiting.")
    end
  end
  if cur and cur:lower() == name then say("[spup] " .. shown .. " is being done now: that one finishes.") end
end

-- spn ---------------------------------------------------------------------

local function finish()
  rune.send_raw("spellup " .. cur .. "\nsmile " .. cur)
  cur = nil
  say("[spup] done - " .. #queue .. " still waiting.")
  later(1, drain)
end

-- Cancel: one cast, then 4 s for an ending line; none - cast again
local cancel_n, stop_cancel = 0, nil
local cancel_wait = util.slot()
local function cancel_done()
  cancel_wait.stop()
  if stop_cancel then stop_cancel(); stop_cancel = nil end
  finish()
end
local function cancel_try()
  if cancel_n >= CANCEL_MAX then cancel_done(); return end
  cancel_n = cancel_n + 1
  rune.send_raw("cast 'cancel' " .. cur)
  cancel_wait.start(4, cancel_try)
end
local function cancel_start()
  cancel_n = 0
  local lc = cur:lower()
  stop_cancel = reader(function(clean)
    local who = clean:match("^(%a+) is not affected by any spells%.$")
      or clean:match("^The magic on (%a+) cannot be cancelled%.$")
      or clean:match("^(%a+) is not affected by anything that can be cancelled%.$")
    if who and who:lower() == lc then cancel_done() end
  end, "spup_cancel")
  cancel_try()
end

-- spn's look: the room's people, between {roomchars} and {/roomchars}. A
-- long entry can wrap ("<name> ... is" / "sitting here."), so the lines
-- are joined and split again at each "here."
local look_wait, chars, stop_chars = false, nil, nil
local look_timeout = util.slot()
local function sitting(name, text)
  for entry in (text .. " "):gmatch("(.-here%.)") do
    if entry:find(name, 1, true) and entry:find("is sitting here%.$") then return true end
  end
  return false
end
local function after_look()
  look_wait = false
  look_timeout.stop()
  if stop_chars then stop_chars(); stop_chars = nil end
  local text = table.concat(chars or {}, " ")
  chars = nil
  if sitting(cur, text) then cancel_start() else finish() end
end
tags.on("roomchars", function(rest)
  if not look_wait then return end
  chars = { rest }
  if stop_chars then stop_chars() end
  stop_chars = reader(function(clean)
    if not clean:find("^{") then chars[#chars + 1] = colors.strip(clean) end
  end, "spup_chars")
end)
tags.on("/roomchars", function()
  if look_wait and chars then after_look() end
end)

local function spn()
  if cur then warn("[spup] still working on " .. cur .. "."); return end
  if #queue == 0 then say("[spup] nobody queued."); return end
  cur = table.remove(queue, 1)
  look_wait = true
  rune.send_raw("look")
  look_timeout.start(30, function() if look_wait then after_look() end end)
end
rune.alias.exact("spn", function() spn() end)

-- The session ---------------------------------------------------------------

-- Gossip toggles: send it, read which way it went (hidden); the wrong way
-- means it was that way already - once more. Only a first toggle on is
-- spup's change. then() runs when the channel is the way wanted
local stop_gos
local gos_timeout = util.slot()   -- the reader's 10 s limit; a new gossip_set replaces it
local function gossip_set(want, then_fn)
  if stop_gos then stop_gos() end
  local second = false
  local function done(ctx)
    stop_gos(); stop_gos = nil
    gos_timeout.stop()
    util.eat_blanks(ctx.line:clean())
    if then_fn then then_fn(second) end
  end
  stop_gos = reader(function(clean, ctx)
    local way = clean:match("^Turning (%u+) the gossip channel%.$")
    if way then
      way = way:lower()
      if way ~= want and not second then
        second = true
        rune.send_raw("gossip")
      elseif way == want and want == "on" then
        done(ctx)
      end
      return false
    end
    if clean:find("^You can also turn off a channel temporarily") then
      if want == "off" then done(ctx) end
      return false
    end
  end, "spup_gossip")
  -- not a session timer: the off toggle is sent as the session ends
  gos_timeout.start(10, function() if stop_gos then stop_gos(); stop_gos = nil end end)
  rune.send_raw("gossip")
end

local clock = util.slot()   -- the session's next step
local function at(secs, fn)
  S.due = os.time() + secs
  clock.start(secs, fn)
end

local function idle() return #queue == 0 and not cur end

local function session_end()
  cancel_session_timers()
  clock.stop()
  S.on, S.phase, S.paused = false, nil, false
  smiles(false)
  say("[spup] session over.")
end

local function wind_down()
  if S.phase ~= "ending" then return end
  if S.gos_changed then gossip_set("off") end
  session_end()
  rune.send("g")
end

local function done()
  S.phase = "ending"
  smiles(false)
  gossip("Spellups done for the moment. Have a good " .. S.tod .. "!")
  at(10, wind_down)
end

local function check_done()
  if S.phase ~= "last" then return end
  if idle() then done() else at(30, check_done) end
end

local function check_last()
  if S.phase ~= "run" then return end
  if idle() then
    gossip("Last call for spellups in " .. S.where .. A.chan .. ". I don't know you're here if you don't smile at me ('"
      .. A.bright_green .. "smile " .. me() .. A.chan .. "').")
    S.phase = "last"
    at(30, check_done)
  else
    at(30, check_last)
  end
end

local function open()
  if S.phase ~= "gossip" then return end
  S.phase = "run"
  local h = tonumber(os.date("!%H", os.time() - 5 * 3600))
  S.tod = (h >= 2 and h < 12) and "morning" or (h >= 12 and h < 18) and "afternoon" or "evening"
  gossip("Good " .. S.tod .. "! Spellups in " .. S.where .. A.chan .. " for the next couple of minutes. "
    .. "Sit for cancel, smile at me when ready. " .. A.bright_yellow .. "You MUST" .. A.chan .. " '" .. A.bright_green .. "smile " .. me() .. A.chan .. "'.")
  at(120, check_last)
  drain()
end

local function arrived()
  S.phase = "gossip"
  spellup.su(nil, "vis")   -- vis after the spellups
  gossip_set("on", function(second)
    S.gos_changed = not second
    open()
  end)
end

local function low_mana(min) return mana_pct() <= min end

function drain()
  if not S.on or not (S.phase == "run" or S.phase == "last") then return end
  if S.paused or cur or #queue == 0 then return end
  if low_mana(EACH_MANA) then
    S.paused = true
    warn(string.format("[spup] mana %d%% - paused, the queue is kept. Quaff, then spup resume.", math.floor(mana_pct())))
    return
  end
  spellup.su(nil, "vis")   -- vis after the spellups
  spn()
end

local walk_hook
local function start()
  if S.on then warn("[spup] already on."); return end
  local cfg = player.get("spup", "[spup] not started:")
  if not cfg then return end
  local room, where = tonumber(cfg.room), cfg.where
  if not room or type(where) ~= "string" or where == "" then
    warn("[spup] not started: spup needs room (a vnum) and where (text) in your character's file.")
    return
  end
  if low_mana(START_MANA) then
    warn(string.format("[spup] mana %d%% - needs more than %d%% to start. Nothing started.", math.floor(mana_pct()), START_MANA))
    return
  end
  S.room, S.where = room, where
  cancel_session_timers()
  S.on, S.phase, S.paused, S.gos_changed = true, "walk", false, false
  queue, told = {}, {}
  smiles(true)
  if game.room and game.room.num == room then arrived(); return end
  say("[spup] heading to the spup room (" .. room .. ").")
  walk_hook = true
  later(30, function()
    if S.phase == "walk" then
      walk_hook = false
      warn("[spup] didn't reach the spup room (" .. room .. ") - stopped, nothing announced.")
      session_end()
    end
  end)
  travel.go_vnum(room, "the spup room")
end
rune.gmcp.on("room.info", function()
  if walk_hook and S.phase == "walk" and game.room.num == S.room then
    walk_hook = false
    arrived()
  end
end, { name = "spup_walk" })

local function stop()
  if not S.on then say("[spup] not on."); return end
  queue = {}
  if S.phase == "run" or S.phase == "last" then done(); return end
  if S.phase == "ending" then return end
  walk_hook = false
  if S.gos_changed then gossip_set("off") end
  session_end()
end

local function status()
  local left = math.max(S.due - os.time(), 0)
  if S.phase == "run" then left = left + 40
  elseif S.phase == "last" then left = left + 10
  elseif S.phase ~= "ending" then left = 160 end
  local t = string.format("%d:%02d", math.floor(left / 60), left % 60)
  if #queue > 0 then
    say("[spup] on (" .. S.phase .. ") - " .. #queue .. " waiting - over in about " .. t .. " once they're done.")
  else
    say("[spup] on (" .. S.phase .. ") - nobody waiting - over in about " .. t .. ".")
  end
end

rune.alias.exact("spup", function(args)
  local a, b, c = trim(args):match("^(%S*)%s*(%S*)%s*(.*)$")
  if a == "on" then start(); return end
  if a == "off" then stop(); return end
  if a == "blacklist" then blacklist_cmd(b, c); return end
  if a == "resume" then
    if not S.paused then say("[spup] not paused."); return end
    S.paused = false
    say("[spup] resumed.")
    drain()
    return
  end
  if a == "test" then
    test = b ~= "off"
    if test then say("[spup] test mode on - gossips are only shown here."); return end
    warn("[spup] test mode off - gossips are sent for real.")
    return
  end
  if S.on then status(); return end
  say("[spup] off. spup on starts a session.")
end)

-- Help (client/help.lua): /help
local help = require("client.help")
help.add("spup", "spup [on | off | resume | test [off]]", "a spellup session in your spup room (your character's spup section): walk, announce, spell up everyone who smiles; more than 60% mana to start, 30% before each person (else paused: quaff, then resume); bare: its state; test: gossips only shown")
help.add("spup blacklist", "spup blacklist [add|remove <name>]", "names spup never queues; alone: the list")
help.add("spn", "spn", "spellup next: the first in the queue")
help.add("spq", "spq [clear]", "the spellup queue, or empty it")
