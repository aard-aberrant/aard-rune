-- Spellups (require("modules.spellup")): su - your spellups, with
-- autoassist left as it was.
--   su [args]   the spell list: your character's su,
--               or your subclass section's own su in its place. %0 is what
--               you typed after su, %1 %2 its words; {key} your values;
--               ";" between commands. No su set: a warning, nothing sent.
--   spellup.su(args, tail, done)   the same for other modules (spup, batch)
-- For example, in your character's file: su = "spellup luck %0;spellup int %0;spellup %0"

local util = require("client.util")
local player = require("modules.core.player")   -- the spell list
local game = require("modules.core.game")       -- fighting or not

local spellup = {}

-- The spell list: the subclass's own su, else the character's; nil after a
-- warning when neither is set
local function body()
  local C = player.class()
  local b = C and type(C.su) == "string" and C.su or nil
  if b then return b end
  b = player.get("su", "[su] no spell list:")
  if b ~= nil and type(b) ~= "string" then util.warn("[su] su in your character's file is a string: \"spellup %0\"."); return nil end
  return b
end

-- The commands with what was typed after su, one per line; nil if there's
-- no list or a {key} is missing (each warned about). A command left empty
-- is dropped
local function expand(args)
  local b = body()
  if not b then return nil end
  b = player.fill(b)
  if not b then return nil end
  args = (args or ""):match("^%s*(.-)%s*$")
  local w = {}
  for word in args:gmatch("%S+") do w[#w + 1] = word end
  local cmds = {}
  for part in b:gmatch("[^;]+") do
    local cmd = part:gsub("%%0", function() return args end)
                    :gsub("%%(%d)", function(n) return w[tonumber(n)] or "" end)
    cmd = cmd:match("^%s*(.-)%s*$")
    if cmd ~= "" then cmds[#cmds + 1] = cmd end
  end
  return table.concat(cmds, "\n")
end

-- su: the spellups with autoassist left as it was. GMCP "config autoassist"
-- first - it changes nothing; its reply (package config,
-- { "autoassist" : "YES" }, seen) says what it is: YES -
-- autoassist off, the spellups, autoassist on, sent together (the game runs
-- them in order); NO - the spellups alone. GMCP waits in the game's command
-- queue like a typed command, in order, so in
-- a fight a reply is late by what's queued - no short timeout: 60 s only
-- clears a lost reply (a warning). No triggers on game lines.
-- tail: commands sent after the spellups (spup's vis). done: called once
-- the game has run them - a second "config autoassist" sent after them,
-- answered in order (batch resume waits on it); never if they're lost or
-- not sent. spellup.su returns false when there's no su to send.
-- Fighting (state 8): at once the query and "config autoassist off" (its
-- reply, the off's confirmation, is skipped); the spellups held (game.defer)
-- for the first char.status that isn't fighting - the
-- gap after a kill - then autoassist on after them if it was on. A gap
-- before the reply waits for it. Another su while one is queued replaces
-- its spellups and keeps the state first read.
-- Cost: a GMCP handler on config, a test each; the gap is game.defer's
local SU_LOST = 60
local SU_RAN = 300   -- seconds for done's reply: it waits behind the spellups

-- The config autoassist messages out, in order: per one sent, fn(was_on)
-- for its reply, or false to skip it. Replies come in the order sent
local aa_wait = {}
local aa_timer = util.slot()
local su_pending   -- out of a fight: waiting for the reply
local fq           -- in a fight: { cmds, tail, was (nil until the reply), gap }
local function aa_send(msg, fn, secs)
  aa_wait[#aa_wait + 1] = fn or false
  rune.gmcp.send(msg)
  aa_timer.start(secs or SU_LOST, function()
    if #aa_wait == 0 then return end
    aa_wait = {}   -- a lost reply: the order can't be trusted any more
    local unsent = su_pending or fq
    su_pending, fq = false, nil
    game.defer_cancel("su")
    util.warn("[su] no GMCP autoassist reply in " .. (secs or SU_LOST) .. " s - " .. (unsent
      and "no spellups sent; check autoassist."
      or "the spellups were sent, but anything waiting for them to finish won't go on."))
  end)
end
rune.gmcp.on("config", function(d)
  local v = type(d) == "table" and d.autoassist
  if not v or #aa_wait == 0 then return end
  local fn = table.remove(aa_wait, 1)
  if #aa_wait == 0 then aa_timer.stop() end
  if fn then fn(tostring(v):upper() == "YES") end
end, { name = "su_assist_state" })
-- A disconnect: no reply to come, and the held spellups go (game.defer's do)
rune.hooks.on("disconnected", function()
  if #aa_wait == 0 and not fq then return end
  aa_timer.stop()
  aa_wait = {}
  if fq then util.warn("[su] disconnected - queued spellups dropped; autoassist may still be off.")
  elseif su_pending then util.warn("[su] disconnected - no spellups sent.") end
  su_pending, fq = false, nil
end, { name = "su_disconnected" })

-- done's marker: a query after what was just sent, answered once it's run
local function ran(done)
  if done then aa_send("config autoassist", function() done() end, SU_RAN) end
end

local function su_now(cmds, tail, done)
  if su_pending then util.warn("[su] still waiting for GMCP's autoassist reply."); return false end
  su_pending = true
  aa_send("config autoassist", function(was_on)
    su_pending = false
    if was_on then rune.send_raw("autoassist off\n" .. cmds .. "\nautoassist on" .. tail)
    else rune.send_raw(cmds .. tail) end
    ran(done)
  end)
  return true
end

local function fq_fire()
  if not (fq and fq.gap and fq.was ~= nil) then return end
  local q = fq
  fq = nil
  rune.send_raw(q.cmds .. (q.was and "\nautoassist on" or "") .. q.tail)
  ran(q.done)
end

function spellup.su(args, tail, done)
  local cmds = expand(args)
  if not cmds then return false end
  tail = tail and ("\n" .. tail) or ""
  if fq then   -- one queued: its spellups replaced, its state kept
    fq.cmds, fq.tail, fq.done = cmds, tail, done
    util.say("[su] replaced the queued spellups.")
    return true
  end
  if game.state ~= 8 then return su_now(cmds, tail, done) end
  if su_pending then util.warn("[su] still waiting for GMCP's autoassist reply."); return false end
  local q = { cmds = cmds, tail = tail, done = done }
  fq = q
  aa_send("config autoassist", function(was_on)
    if fq ~= q then return end
    q.was = was_on
    fq_fire()
  end)
  aa_send("config autoassist off")   -- its confirmation skipped
  game.defer("su", function()
    if fq ~= q then return end
    q.gap = true
    fq_fire()
  end)
  util.say("[su] fighting - autoassist off (if on), spellups queued for the next gap between kills.")
  return true
end

rune.alias.exact("su", function(args) spellup.su(args) end)

-- Help (client/help.lua): /help
local help = require("client.help")
help.add("su", "su [args]", "your spellups: su from your character's file (your subclass's own in classes.lua in its place); autoassist is turned off around them and left as it was; in a fight they wait for the gap after a kill")

return spellup
