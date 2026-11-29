-- Drinking a consumable from a priority list (require("modules.quaff")):
-- heal, mana or moves in data/player.lua may be one command or a list,
-- best first -
--   heal = { "quaff 'potion incompletehealing'", "quaff '201heal potion'" },
-- quaff.drink(key, cb, who) takes the first the medkit has: "get <item>
-- <medkit>" for each in turn until one is got, then its own command (the
-- quaff). cb(true, cmd) once it's sent; cb(false) when none is left (said,
-- naming who: "[qa] no heal left - tried ..."). Used by qa qs qd sq
-- (modules/aliases.lua), spup and batch.
-- With medkit "" (in your inventory) there's no get: each command is sent
-- in turn until one isn't answered "You do not have that item." within
-- NO_MEDKIT_WAIT seconds.
-- One drink at a time: one asked for while another is under way waits
-- its turn (qa;qa drinks two).
-- Game text, seen live (the user, 2026-11-28):
--   You get an empty vial from a bag of medical supplies.   (a get)
--   You do not see that in the bag of miscellaneous equipment.
--   You do not have that item.                (spup's, tt++'s pattern)
-- A failed get's line is hidden (the next one is tried); the one got, and
-- the quaff, show as the game sends them. A get line about a corpse (loot
-- in a fight) isn't taken for the answer.
-- Cost: nothing per line; while a get or quaff is waiting, two triggers.
local util = require("lib.util")
local player = require("modules.player")   -- the lists, medkit

local Q = {}
local REPLY_WAIT = 10        -- seconds for a get's answer
local NO_MEDKIT_WAIT = 3     -- seconds for a quaff to be refused

local queue = {}             -- { key, cb, who }, the first under way
local wait_off               -- the waiting triggers' remover, or nil

-- Wait for one of two lines: ok(ctx) / bad(ctx), or timeout() after secs
local function wait(ok_pat, bad_kind, bad_pat, secs, ok, bad, timeout)
  local t1, t2, tm
  local function off()
    if t1 then t1:remove(); t2:remove(); tm:cancel(); t1 = nil end
    wait_off = nil
  end
  t1 = ok_pat and rune.trigger.regex(ok_pat, function(_, ctx)
    if ctx.line:clean():find("corpse", 1, true) then return end   -- loot, not ours
    off()
    return ok(ctx)
  end, { name = "quaff_ok" }) or { remove = function() end }
  t2 = rune.trigger[bad_kind](bad_pat, function(_, ctx)
    off()
    return bad(ctx)
  end, { name = "quaff_bad" })
  tm = rune.timer.after(secs, function() off(); timeout() end)
  wait_off = off
end

local run_next

-- The next step's triggers are made after the line being read: Rune matches
-- the rest of a line's pass again after a trigger is added, so one made in
-- a reply's handler could take that same reply for its own
local function after_line(fn) rune.timer.after(0.05, fn) end

local active   -- the job under way, or nil

local function done(job, ok, cmd)
  if active ~= job then return end   -- cancelled meanwhile
  active = nil
  table.remove(queue, 1)
  if job.cb then job.cb(ok, cmd) end
  after_line(run_next)
end

local function try(job, list, i, medkit)
  if active ~= job then return end   -- cancelled meanwhile
  local cmd = list[i]
  if not cmd then
    util.warn(job.who .. " no " .. job.key .. " left - tried " .. table.concat(list, ", ") .. ".")
    done(job, false)
    return
  end
  if medkit == "" then
    rune.send_raw(cmd)
    wait(nil, "exact", "You do not have that item.", NO_MEDKIT_WAIT,
      nil,
      function(ctx) after_line(function() try(job, list, i + 1, medkit) end); return util.hide(ctx) end,
      function() done(job, true, cmd) end)
    return
  end
  local item = cmd:match("^%S+%s+(.+)$") or cmd
  rune.send_raw("get " .. item .. " " .. medkit)
  wait("^You get .+ from .+\\.$", "regex", "^You do not see that in .+\\.$", REPLY_WAIT,
    function()
      rune.send_raw(cmd)
      done(job, true, cmd)
    end,
    function(ctx) after_line(function() try(job, list, i + 1, medkit) end); return util.hide(ctx) end,
    function()
      util.warn(job.who .. " no answer to get " .. item .. " in " .. REPLY_WAIT .. " s - nothing drunk.")
      done(job, false)
    end)
end

function run_next()
  local job = queue[1]
  if active or not job then return end
  active = job
  local list = player.list(job.key)
  local medkit = player.fill("{medkit}")
  if not (list and medkit) then done(job, false); return end   -- warned
  try(job, list, 1, medkit)
end

function Q.drink(key, cb, who)
  queue[#queue + 1] = { key = key, cb = cb, who = who or "[quaff]" }
  after_line(run_next)   -- (asked for from a reply's handler: not on that line)
end

-- Drop who's drinks, the one under way too (a batch ended - in a fight
-- nothing more is sent): a get already answered isn't followed by its quaff
function Q.cancel(who)
  for i = #queue, 1, -1 do
    if queue[i].who == who then table.remove(queue, i) end
  end
  if active and active.who == who then
    if wait_off then wait_off() end
    active = nil
    after_line(run_next)
  end
end

return Q
