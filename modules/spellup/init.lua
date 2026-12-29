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
local defer = require("modules.defer")          -- holds the spellups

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
-- That is out of a fight. In one: the same query, then
--   autoassist off; defer {<the spellups>; autoassist on; <tail>}
-- or without the two autoassists if it was off (modules/defer/init.lua: dq
-- lists it; dropped with defer pop, autoassist stays off). done isn't
-- called: batch asks only out of a fight. The same su while held: kept once.
-- Cost: a GMCP handler on config, a test each
local SU_LOST = 60
local SU_RAN = 300   -- seconds for done's reply: it waits behind the spellups

-- The config autoassist messages out, in order: per one sent, fn(was_on)
-- for its reply, or false to skip it. Replies come in the order sent
local aa_wait = {}
local aa_timer = util.slot()
local su_pending   -- waiting for the reply
local function aa_send(msg, fn, secs)
  aa_wait[#aa_wait + 1] = fn or false
  rune.gmcp.send(msg)
  aa_timer.start(secs or SU_LOST, function()
    if #aa_wait == 0 then return end
    aa_wait = {}   -- a lost reply: the order can't be trusted any more
    local unsent = su_pending
    su_pending = false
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
-- A disconnect: no reply to come
rune.hooks.on("disconnected", function()
  if #aa_wait == 0 then return end
  aa_timer.stop()
  aa_wait = {}
  if su_pending then util.warn("[su] disconnected - no spellups sent.") end
  su_pending = false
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

-- By defer: one with autoassist on and one without
local function su_defer(cmds, tail)
  local list = cmds:gsub("\n", "; ")
  local after = tail:gsub("\n", "; ")
  local on, plain = "{" .. list .. "; autoassist on" .. after .. "}", "{" .. list .. after .. "}"
  -- held already: autoassist is off by the first one's doing, so no query
  if defer.has(on) then defer.add(on); return true end
  if su_pending then util.warn("[su] still waiting for GMCP's autoassist reply."); return false end
  su_pending = true
  aa_send("config autoassist", function(was_on)
    su_pending = false
    if was_on then rune.send_raw("autoassist off") end
    defer.add(was_on and on or plain)
  end)
  return true
end

function spellup.su(args, tail, done)
  local cmds = expand(args)
  if not cmds then return false end
  tail = tail and ("\n" .. tail) or ""
  if game.state == 8 then return su_defer(cmds, tail) end
  return su_now(cmds, tail, done)
end

rune.alias.exact("su", function(args)
  spellup.su(args)
end)

-- Help (client/help.lua): /help
local help = require("client.help")
help.add("su", "su [args]", "your spellups: su from your character's file (your subclass's own in classes.lua in its place); autoassist is turned off around them and left as it was; in a fight they are deferred to the gap after a kill (dq lists them)")

return spellup
