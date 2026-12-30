-- The target: the one mob you're after, shared by everything. At heart an area and a keyword; the name and room
-- come along when the source knows them. Any of them can be missing:
--   name   the mob's full name ("an amazon warrior") - checks where's answers
--   kw     a keyword the game takes for it - k attacks by it (modules/combat/init.lua)
--   zone   its area (GMCP zone)
--   room   its room's name - walked to as given, never guessed
--   src    who set it: "manual" (target, gm), "quest" (qx)
--   no_check  true: no where check, on setting it or entering its area - the
--          setter saw the mob, and where can't find it (areas' fury: huntphil)
-- Commands:
--   target          shows it
--   target <kw>     sets it: that keyword, area unknown
--   target clear    drops it
--   gm              goes to it: to its area if that's elsewhere, else to
--                   its room - the known one, else the one where gives
--   gm <mob>        target <mob>, then gm
-- On entering the target's area - any area, while its area is unknown -
-- and on setting one, once a walk has ended, where checks whether the mob
-- is here: by name when there is one (where.probe, which also finds a
-- keyword), else by keyword. Found with no area set: this is its area.
-- The check's lines are hidden; it says the room where found it in (and
-- the keyword, when that's new), or that where can't find it in its area.
-- A quest target is cleared by GMCP when it dies (modules/cpquest/quest.lua); any other
-- stays until target clear - nothing else says reliably that it died.
-- target.on_change(fn): fn(t) whenever it's set, cleared, or learns its
-- room, keyword or area (modules/cpquest/campaign.lua's pane row shows the room)
-- target.learn_kw(kw): a keyword found elsewhere, kept if it has none
-- target.on_attack(fn): fn(kw) as k or kk is sent at a mob, the target or
-- one you named (modules/combat/init.lua calls target.attacked(kw))

local util = require("client.util")
local view = require("client.ui.view")
local game = require("modules.core.game")       -- the area you're in
local tags = require("modules.core.tags")       -- no check while a walk is running
local where = require("modules.core.where")   -- is the mob here, and in which room
local travel = require("modules.travel")   -- go_area, go_room
local areas = require("modules.core.areas")   -- areas.data, zone_of, same_area, mob_keyword

-- The keyword: a School of Horror mob's saved one when none is given (its
-- names aren't its keywords) - set with the target, so k has it at once,
-- and tried first by the check
local function first_kw(t) return t.kw or areas.mob_keyword(t.name, t.zone or game.room.zone) end

local target = {}

local say, warn, trim = util.say, util.warn, util.trim

local cur        -- the target, or nil
local pending    -- a check is owed (new area, or a new target)
local want, idle -- the check's timer on / off (below)
local checking   -- a check's where is out
local last_zone  -- the area you were last in

local function label(t) return t.name or t.kw or "?" end

local function area_name(zone)
  local a = zone and areas.data[zone]
  return a and a.name or zone
end

-- target.name: what the status row shows (widgets/target.lua) - the
-- name, else the keyword; nil while none is set
local V = view.provides("aard.target", "the target", {
  ["target.name"] = { "text", "the target's name, else its keyword; nil: none" },
})
local listeners = {}
function target.on_change(fn) listeners[#listeners + 1] = fn end
local function changed()
  V.set("target.name", cur and (cur.name or cur.kw) or nil); V.publish()
  for _, fn in ipairs(listeners) do fn(cur) end
end

local attack_fns = {}
function target.on_attack(fn) attack_fns[#attack_fns + 1] = fn end
function target.attacked(kw) for _, fn in ipairs(attack_fns) do fn(kw) end end

function target.get() return cur end

function target.set(t)
  t.kw = first_kw(t)
  cur = t
  pending = not t.no_check
  want()
  say("[target] " .. label(t) .. (t.zone and (" in " .. area_name(t.zone)) or "") .. ".")
  changed()
end

-- A keyword found for the target elsewhere (modules/hunt/init.lua's probe): kept
-- if it has none yet
function target.learn_kw(kw)
  if cur and not cur.kw and kw then cur.kw = kw; changed() end
end

-- Drops the target - with `src`, only one that source set
function target.clear(src)
  if cur and (not src or cur.src == src) then cur, pending = nil, false; idle(); changed() end
end

-- Is the mob here? See the top. Learns kw, and zone/room/name when unset
local function check()
  local t, zone = cur, game.room.zone
  checking = true
  local function found(kw, name, room, why)
    checking = false
    if why == where.DISCONNECTED then last_zone = nil; return end   -- checked again after the login
    if cur ~= t then return end
    if not room then
      -- Not found: said only in its own area - while the area is unknown
      -- the check runs in every area you enter
      if areas.same_area(t.zone, zone) then warn("[target] " .. label(t) .. ": where can't find it in this area.") end
      return
    end
    local news = { "in " .. room }   -- where it is now, as where says
    if not t.zone then t.zone = zone end
    t.room = t.room or room
    if not t.kw then
      t.kw = kw
      news[#news + 1] = "keyword " .. kw
    end
    t.name = t.name or name
    say("[target] " .. label(t) .. ": " .. table.concat(news, ", ") .. ".")
    changed()
  end
  if t.name then
    where.probe(t.name, function(kw, room, why) found(kw, t.name, room, why) end, first_kw(t))
  else
    where.ask(t.kw, function(name, room) found(t.kw, name, name and room, not name and room) end)
  end
end

rune.gmcp.on("room.info", function()
  if game.room.zone ~= "" and game.room.zone ~= last_zone then
    last_zone = game.room.zone
    pending = not (cur and cur.no_check)
    want()
  end
end, { name = "target_area" })

-- A check waits for the walk to end and for where to be free: a 1 s timer,
-- only while one is owed with a target set - from target.set (you, gm, qx,
-- cn: every source) or entering a new area, until the check runs or the
-- target goes (it ran every second, target or not).
-- Cost: none with no check owed; else one timer call a second, a few s
local check_h
local function tick()
  if not (pending and cur) then idle(); return end
  if checking or tags.walking() or where.busy() then return end
  local zone = game.room.zone
  if zone == "" then return end
  pending = false
  idle()
  if cur.zone and not areas.same_area(cur.zone, zone) then return end   -- not its area
  check()
end
-- The first try at once - just after the handler that set the target or
-- entered the area (a 0 s timer), so a walk it starts
-- counts as running - then each second
function want()
  if check_h or not (pending and cur) then return end
  check_h = rune.timer.every(1, tick, { name = "target_check" })
  rune.timer.after(0, function() if check_h then tick() end end)
end
function idle()
  if check_h then check_h:cancel(); check_h = nil end
end

function target.go()
  local t = cur
  if not t then warn("[target] no target - target <kw>, gm <mob> or qx."); return end
  local here = game.room.zone
  if t.zone and not areas.same_area(t.zone, here) then travel.go_area(t.zone); return end
  if t.room then travel.go_room(t.zone or here, t.room, "target " .. label(t)); return end
  -- No room: ask where, once it's free
  if checking or where.busy() then
    rune.timer.after(1, function() if cur == t then target.go() end end)
    return
  end
  checking = true
  local function walk(kw, name, room)
    checking = false
    if cur ~= t then return end
    if not name then warn("[target] " .. (room or (label(t) .. " isn't in this area."))); return end
    t.kw, t.name, t.zone, t.room = t.kw or kw, t.name or name, here, room
    changed()
    travel.go_room(here, room, "target " .. label(t))
  end
  if t.kw then
    where.ask(t.kw, function(name, room) walk(t.kw, name, room) end)
  else   -- a name only (campaign, quest): find a keyword that fits
    where.probe(t.name, function(kw, room, why) walk(kw, kw and t.name, room or why) end, first_kw(t))
  end
end

local function target_cmd(args)
  local text = trim(args)
  if text == "clear" then
    target.clear()
    say("[target] cleared.")
    return
  end
  if text ~= "" then
    target.set({ kw = text, src = "manual" })
    return
  end
  if not cur then say("[target] none."); return end
  say(string.format("[target] %s - keyword %s, %s, room %s (%s)", label(cur), cur.kw or "?",
    cur.zone and area_name(cur.zone) or "area ?", cur.room or "?", cur.src or "?"))
end

rune.alias.exact("target", target_cmd)
rune.alias.exact("t", target_cmd)

rune.alias.exact("gm", function(args)
  local text = trim(args)
  if text ~= "" then target.set({ kw = text, src = "manual" }) end
  target.go()
end)

-- Help (client/help.lua): /help
local help = require("client.help")
help.add("target", "target / t [kw | clear]", "show the target, set it by keyword, or drop it")
help.add("gm", "gm [mob]", "go to the target (its area, then its room); with a mob: target it first")

return target
