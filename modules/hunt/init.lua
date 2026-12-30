-- Hunting. Both read the game's hunt replies - game
-- text, there is no GMCP for hunt - with triggers that are on only while
-- one runs. Starting either stops the other.
--   autohunt [mob]   hunt, take the direction it gives, hunt again ... until
--                    you arrive or hunt can't lead you there. A fight pauses
--                    it: the next hunt goes when GMCP says the fight is over.
--                    It ends when you attack the mob (k, kk) or are fighting
--                    it (GMCP's enemy), and when you leave the area: hunt may
--                    name another of the same name, and would walk you off
--                    No mob: the target (below)
--   hunt [mob]       the game's hunt; no mob: the target (below)
--   autohuntoff      stop it
--   hqq [mob]        the hunt trick: hunt 1.mob, 2.mob, 3.mob ... A reply
--                    with a direction means that one can be hunted, so it's
--                    the wrong one; "unable to hunt that target" (or "is
--                    here!") marks the right one, which becomes the target
--                    (modules/target/init.lua: N.mob, and its check finds the room).
--                    No mob: the target's keyword
--   hqof             give up on an hqq
-- The target, for autohunt and hunt: its keyword as it is ("2.warrior"). A
-- target with only a name (quest, campaign, before the area check has
-- answered): where.probe finds the keyword with where - in this area
-- only, as hunt is - and the target keeps it (target.learn_kw)
-- The replies:
--   You are confident that X passed through here, heading D.
--   You are certain that X is D from here.
--   You have no idea what you're doing, but maybe X is|left D?   (hqq: wrong)
--   X is here!
--   No one in this area by the name X
--   You seem unable to hunt that target for some reason.
--   You couldn't find a path to X from here.
--   Not while you are fighting!
-- Cost: nothing while none runs; during an autohunt also a compare a
-- char.status in a fight, and one a room.

local util = require("client.util")
local colors = require("client.ui.colors")     -- uncolor: the enemy's name
local game = require("modules.core.game")       -- fighting or not
local target = require("modules.target")   -- hqq's mob becomes it; the default mob
local where = require("modules.core.where")   -- probe: a keyword for a target with only a name

local say, warn, trim = util.say, util.warn, util.trim

local mode       -- nil, "auto" or "trick"
local mob        -- autohunt: what's hunted; hqq: the keyword
local n = 1      -- hqq: the number being tried
local OWED = "autohunt"   -- game.defer's key: a hunt owed once the fight ends
-- The reply triggers exist only while a hunt runs (util.group)
local replies = util.group()
local on = replies.set

local watch = {}   -- autohunt's GMCP handlers, only while it runs

local function stop(why)
  if not mode then return end
  local was = mode
  mode = nil
  game.defer_cancel(OWED)
  on(false)
  for _, w in ipairs(watch) do w:remove() end
  watch = {}
  if why then
    say((was == "auto" and "[autohunt] off - " or "[hqq] ") .. why .. (was == "auto" and (" (" .. mob .. ")") or ""))
  end
end

local hunt
local function owed() if mode == "auto" then hunt() end end
function hunt()
  if mode == "trick" then rune.send_raw("hunt " .. n .. "." .. mob); return end
  -- held only while fighting: out of a fight game.defer would run owed
  -- now, and owed is this
  if game.state == 8 then game.defer(OWED, owed); return end
  rune.send_raw("hunt " .. mob)
end

-- A direction: autohunt walks it and hunts again; for hqq, a wrong mob
local function direction(dir)
  if mode == "auto" then
    rune.send_raw(dir)
    hunt()
    return
  end
  say("[hqq] wrong mob - " .. n .. "." .. mob)
  n = n + 1
  hunt()
end

local function found(how)
  local kw = n .. "." .. mob
  say("[hqq] " .. how .. " - " .. kw)
  stop()
  target.set({ kw = kw, src = "manual" })
end

local count = 0
local function add(pat, fn, mode)
  replies.add(mode or "regex", pat, fn, { name = "hunt_" .. count })
  count = count + 1
end

add("^You are confident that .+ passed through here, heading (\\w+)\\.", function(m) direction(m[1]) end)
add("^You are certain that .+ is (\\w+) from here\\.", function(m) direction(m[1]) end)
add("^You have no idea what you're doing, but maybe .+ (?:is|left) \\w+", function()
  if mode == "trick" then direction() end
end)
-- contains + a check: the regex ^.+ is here!$ cost 600 ns a line (client/util.lua)
add(" is here!", function(_, ctx)
  if not ctx.line:clean():find(" is here!$") then return end
  if mode == "auto" then stop("arrived") else found("mob in the room") end
end, "contains")
add("You seem unable to hunt that target for some reason\\.", function()
  if mode == "auto" then stop("that mob can't be hunted") else found("right mob") end
end)
add("^No one in this area by the name ", function()
  stop(mode == "auto" and "no such mob here" or "wrong area, wrong mob, or no_hunt.")
end)
add("^You couldn't find a path to .+ from here\\.$", function()
  if mode == "auto" then stop("no path") else direction() end
end)
rune.hooks.on("disconnected", function() stop("disconnected") end, { name = "hunt_disconnected" })
-- held for the fight's end even if GMCP doesn't say fighting yet
add("^Not while you are fighting!$", function()
  if mode == "auto" then game.defer(OWED, owed, true) end
end)

-- The target's keyword for `who`, to fn(kw) - probed for if it has only a name
local function target_kw(who, fn)
  local t = target.get()
  if t and t.kw then fn(t.kw); return end
  if not (t and t.name) then warn("[" .. who .. "] " .. who .. " <mob> - or set a target first."); return end
  say("[" .. who .. "] finding a keyword for " .. t.name .. "...")
  where.probe(t.name, function(kw, _, why)
    if why == where.DISCONNECTED then return end
    if not kw then warn("[" .. who .. "] no keyword found for " .. t.name .. " in this area."); return end
    target.learn_kw(kw)
    fn(kw)
  end)
end

-- Every word of kw ("2.glare") starts a word of name ("Fuzzy Glare"), as
-- the game takes keywords
local function fits(kw, name)
  name = " " .. name:lower():gsub("[^%w]+", " ")
  local any = false
  for w in kw:lower():gsub("^%d+%.", ""):gmatch("%w+") do
    if not name:find(" " .. w, 1, true) then return false end
    any = true
  end
  return any
end

-- kw is the hunted mob: its keyword, or its full name when it's the target
local function hunted(kw)
  local t = target.get()
  return fits(kw, mob) or (t ~= nil and t.kw == mob and t.name ~= nil and fits(kw, t.name))
end
target.on_attack(function(kw)
  if mode == "auto" and hunted(kw) then stop("attacking it") end
end)

local function autohunt(m)
  stop()
  mode, mob = "auto", m
  on(true)
  local zone = game.room.zone
  watch = {
    rune.gmcp.on("char.status", function()
      if game.state == 8 and game.enemy ~= "" and fits(mob, colors.uncolor(game.enemy or "")) then stop("you're fighting it") end
    end, { name = "hunt_fight" }),
    rune.gmcp.on("room.info", function()
      if game.room.zone ~= "" and game.room.zone ~= zone then stop("you left the area") end
    end, { name = "hunt_area" }),
  }
  say("[autohunt] hunting " .. m .. " - autohuntoff to stop.")
  hunt()
end

rune.alias.exact("autohunt", function(args)
  local m = trim(args)
  if m == "" then target_kw("autohunt", autohunt); return end
  autohunt(m)
end)

-- hunt: the game's own, the target when no mob is given
rune.alias.exact("hunt", function(args)
  local m = trim(args)
  if m ~= "" then rune.send_raw("hunt " .. m); return end
  target_kw("hunt", function(kw) rune.send_raw("hunt " .. kw) end)
end)

rune.alias.exact("autohuntoff", function()
  if mode ~= "auto" then say("[autohunt] not running."); return end
  stop("stopped")
end)

rune.alias.exact("hqq", function(args)
  local m = trim(args)
  if m == "" then
    local t = target.get()
    m = t and t.kw and t.kw:gsub("^%d+%.", "") or ""
    if m == "" then warn("[hqq] hqq <mob> - or set a target with a keyword first."); return end
  end
  stop()
  mode, mob, n = "trick", m, 1
  on(true)
  hunt()
end)

rune.alias.exact("hqof", function()
  if mode ~= "trick" then say("[hqq] not running."); return end
  stop("given up")
end)

-- Help (client/help.lua): /help
local help = require("client.help")
help.add("autohunt", "autohunt [mob]", "hunt and follow its directions until you arrive, attack the mob, leave the area, or it can't lead you there; another fight pauses it; no mob: the target")
help.add("hunt", "hunt [mob]", "the game's hunt; no mob: the target (its keyword, found with where if it has only a name)")
help.add("autohuntoff", "autohuntoff", "stop an autohunt")
help.add("hqq", "hqq [mob]", "the hunt trick: hunt 1.mob, 2.mob ... until the right one, which becomes the target")
help.add("hqof", "hqof", "give up on an hqq")
