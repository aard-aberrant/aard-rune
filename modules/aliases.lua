-- One-line aliases (tt++ conf/aliases.tin). Each sends its commands to the
-- game as they are - none goes through another alias. %0 is everything
-- typed after the alias, %1 %2 %3 its words. {key} is your character's
-- value from data/player.lua, {get key} "get <item> <medkit>" for a
-- consumable (modules/player.lua; the keys declared below) - one missing:
-- a warning, nothing sent. aa, kk (modules/combat.lua), d1-d6
-- (modules/eq.lua) are elsewhere; sleep is below the table. modules/travel.lua's speedwalk
-- hands these over first: su and dd are made of direction letters.

local util = require("lib.util")
local player = require("modules.player")   -- {key}: your things; su per subclass
local game = require("modules.game")       -- su: fighting or not

player.needs("modules.aliases", {
  medkit = "qa qs sq qd get the item from it (\"\": from your inventory)",
  heal = "qa: the verb, then the item (eat fugu) - or a list, best first: the first the medkit has",
  mana = "qs and sq: the verb, then the item - or a list, best first",
  moves = "qd: the verb, then the item - or a list, best first",
  light = "tend: uncurse, then wear it",
})
player.needs("modules.aliases", {
  su = { "su: this subclass's own spellups, in place of the shared one", optional = true },
}, { subclass = true })

local A = {
  gh     = "home",
  su     = "spellup luck %0;spellup int %0;spellup %0",   -- autoassist kept as it was: aliases.su below
  sq     = "spellup;{get mana};{mana}",
  dd     = "c 'dispel magic' %0",
  hh     = "c 'party heal'",
  cv     = "c 57;heighten",          -- night vision, psionic blast
  qa     = "{get heal};{heal}",
  qs     = "{get mana};{mana}",
  qd     = "{get moves};{moves}",
  ll     = "rlook %1 %2 %3;map",
  donate = "gdonate %0",
  tend   = "uncurse;wear {light}",
  f      = "finger %0",
}

local aliases = {}

-- A subclass's own version of an alias: a field of the same name in your
-- subclass's section of data/player.lua (priest's su)
local function class_body(name)
  local C = player.class()
  return C and type(C[name]) == "string" and C[name] or nil
end

-- Alias name's commands with what was typed after it, one per line; nil if
-- name isn't one, false if a {key} is missing (player.fill said which).
-- A command left empty ({get heal} with no medkit) is dropped
local function expand(name, args)
  local body = A[name] and (class_body(name) or A[name])
  if not body then return nil end
  body = player.fill(body)
  if not body then return false end
  args = (args or ""):match("^%s*(.-)%s*$")
  local w = {}
  for word in args:gmatch("%S+") do w[#w + 1] = word end
  local cmds = {}
  for part in body:gmatch("[^;]+") do
    local cmd = part:gsub("%%0", function() return args end)
                    :gsub("%%(%d)", function(n) return w[tonumber(n)] or "" end)
    cmd = cmd:match("^%s*(.-)%s*$")
    if cmd ~= "" then cmds[#cmds + 1] = cmd end
  end
  return table.concat(cmds, "\n")
end

-- Run alias name with what was typed after it. Returns true if name is one
function aliases.run(name, args)
  local cmds = expand(name, args)
  if cmds == nil then return false end
  if cmds then rune.send_raw(cmds) end
  return true
end

-- su: the spellups with autoassist left as it was. GMCP "config autoassist"
-- first - it changes nothing; its reply (package config,
-- { "autoassist" : "YES" }, seen 2026-11-23) says what it is: YES -
-- autoassist off, the spellups, autoassist on, sent together (the game runs
-- them in order); NO - the spellups alone. GMCP waits in the game's command
-- queue like a typed command, in order (the user's test, 2026-11-23), so in
-- a fight a reply is late by what's queued - no short timeout: 60 s only
-- clears a lost reply (a warning). No triggers on game lines (the user).
-- tail: commands sent after the spellups (spup's vis). done: called once
-- the game has run them - a second "config autoassist" sent after them,
-- answered in order (batch resume waits on it); never if they're lost or
-- not sent. aliases.su returns false when there's no su to send.
-- Fighting (state 8): at once the query and "config autoassist off" (its
-- reply, the off's confirmation, is skipped); the spellups queued, as h is
-- (modules/heal.lua), for the first char.status that isn't fighting - the
-- gap after a kill - then autoassist on after them if it was on. A gap
-- before the reply waits for it. Another su while one is queued replaces
-- its spellups and keeps the state first read (the user, 2026-11-23).
-- Cost: GMCP handlers on config and char.status, a test each
local SU_LOST = 60
local SU_RAN = 300   -- seconds for done's reply: it waits behind the spellups

-- The config autoassist messages out, in order: per one sent, fn(was_on)
-- for its reply, or false to skip it. Replies come in the order sent
local aa_wait = {}
local aa_timer
local su_pending   -- out of a fight: waiting for the reply
local fq           -- in a fight: { cmds, tail, was (nil until the reply), gap }
local function aa_send(msg, fn, secs)
  aa_wait[#aa_wait + 1] = fn or false
  rune.gmcp.send(msg)
  if aa_timer then aa_timer:cancel() end
  aa_timer = rune.timer.after(secs or SU_LOST, function()
    aa_timer = nil
    if #aa_wait == 0 then return end
    aa_wait = {}   -- a lost reply: the order can't be trusted any more
    su_pending, fq = false, nil
    util.warn("[su] no GMCP autoassist reply in " .. SU_LOST .. " s - no spellups sent; check autoassist.")
  end)
end
rune.gmcp.on("config", function(d)
  local v = type(d) == "table" and d.autoassist
  if not v or #aa_wait == 0 then return end
  local fn = table.remove(aa_wait, 1)
  if #aa_wait == 0 and aa_timer then aa_timer:cancel(); aa_timer = nil end
  if fn then fn(tostring(v):upper() == "YES") end
end, { name = "su_assist_state" })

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

function aliases.su(args, tail, done)
  local cmds = expand("su", args)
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
  util.say("[su] fighting - autoassist off (if on), spellups queued for the next gap between kills.")
  return true
end

rune.gmcp.on("char.status", function()
  if fq and not fq.gap and game.state ~= 8 then fq.gap = true; fq_fire() end
end, { name = "su_gap" })

-- #N {a;b}: the group, N times (a;b;a;b ...), as tt++ did. Rune's own #N
-- repeats one command only - it splits at ; first. Run here, not as a
-- rewrite: Rune would echo and keep in history the whole expanded line.
-- Echoed and kept as typed instead; after history_typed (modules/history.lua,
-- priority 50), so history.log has it as typed too
local MAX_REPEAT = 100
rune.hooks.on("input", function(text, ctx)
  if ctx.mode ~= "command" then return end
  local n, group = text:match("^%s*#(%d+)%s*{(.*)}%s*$")
  if not n then return end
  n = tonumber(n)
  if n < 1 or n > MAX_REPEAT then
    util.warn("[alias] #N {...}: N from 1 to " .. MAX_REPEAT .. ".")
    return false
  end
  local echo, show = rune.hooks.call("echo", text)
  if show then rune.echo(echo) end
  rune.history.add(text)
  local reps = {}
  for i = 1, n do reps[i] = group end
  rune.send(table.concat(reps, rune.config.get("command_separator")))
  return false
end, { name = "alias_repeat_group", priority = 60 })

-- Each in /help (lib/help.lua) as what it sends - no list to
-- keep: a new one here gets its help too
local help = require("lib.help")
-- qa qs qd sq drink through modules/quaff.lua: the first of a list the
-- medkit has (their bodies in A are what /help shows)
local quaff = require("modules.quaff")
local DRINK = { qa = "heal", qs = "mana", qd = "moves", sq = "mana" }
for name, body in pairs(A) do
  local su = name == "su"
  local key = DRINK[name]
  local fn
  if su then fn = function(args) aliases.su(args) end
  elseif key then
    fn = function()
      if name == "sq" then rune.send_raw("spellup") end
      quaff.drink(key, nil, "[" .. name .. "]")
    end
  else fn = function(args) aliases.run(name, args) end end
  rune.alias.exact(name, fn)
  local usage = name .. (body:find("%%[0-9]") and " [args]" or "")
  help.add(name, usage, "sends: " .. body:gsub("%%0", "<args>"):gsub("%%(%d)", "<arg%1>"):gsub(";", "; ")
    .. (body:find("{", 1, true) and " ({...}: yours, from data/player.lua - /player)" or "")
    .. (su and " (unless your subclass's section of data/player.lua has its own su)" or "")
    .. (key and (" - " .. key .. " may be a list, best first: the first the medkit has") or "")
    .. (su and "; autoassist is toggled first and left as it was" or ""))
end

-- sleep: the regen ring on, then sleep; once you're up (wake, stand,
-- attacked) the ring off and your wake_ring back on (modules/eq.lua's
-- regen_on / off_on_wake - the user, 2026-12-01)
local eq = require("modules.eq")
rune.alias.exact("sleep", function() eq.regen_on(); rune.send_raw("sleep"); eq.off_on_wake(true) end)
help.add("sleep", "sleep", "the regen ring on (if it isn't), then sleep; once you're up (wake, stand ...) the ring off into the eq bag and your wake_ring back on")

return aliases
