-- Zone scripts (tt++ modules/areas.tin): modules/zones/<zone>.lua exists only while
-- you're in that GMCP zone - read when you enter it, removed when you leave.
-- So a zone's triggers and aliases cost nothing elsewhere, and can't take
-- a line from anything else there. No list to keep: the file's name is the
-- zone's (modules/zones/geniewish.lua for zone geniewish).
-- A script is a chunk that gets one argument, A - the same calls as rune.*,
-- every one recorded so leaving the zone removes it:
--   A.trigger.regex/exact/starts/contains, A.alias.exact/regex,
--   A.timer.after/every, A.gmcp.on, A.hooks.on
--   A.help(name, usage, desc)  a command of the script's in /help
--                    (lib/help.lua) while the script is loaded
--   A.on_unload(fn)  fn() just before the script goes (stop things, give
--                    up the info pane)
--   A.keep()         from an on_unload fn: stay until the next zone change
--                    (in the middle of something that leaves and comes back)
--   A.zone           the zone
--   A.on_room(vnum, fn)  fn() each time you arrive in that room (GMCP
--                    room.info with a new vnum - not a look, not the same
--                    room again; the first room.info after a load or
--                    login isn't an arrival). In a fight it waits for the
--                    fight's end, and is dropped if you've left by then
--                    (the user, 2026-11-30). Cost: one table lookup per
--                    room while the script is loaded
-- A zone script's alias may not reuse a name that exists outside it: Rune keys
-- aliases by name, so it would replace that one, and removing it would
-- delete it. Such a name is refused with a warning.
-- A command that has to work from elsewhere ("bcc find") goes in an
-- always-loaded module instead.
--   zonescripts   the scripts there are, and which one is loaded
-- Requires the libraries and game only; zone scripts require whatever they use.
local util = require("lib.util")
local game = require("modules.game")   -- the zone you're in
local help = require("lib.help")   -- a zone script's commands, while it's loaded

local say, warn = util.say, util.warn

local DIR = rune.config_dir .. "/modules/zones/"
local loaded      -- { zone, handles, unload, keep } or nil

local function exists(zone)
  if not zone:match("^[%w_-]+$") or zone == "loader" then return false end
  local f = io.open(DIR .. zone .. ".lua", "r")
  if f then f:close(); return true end
  return false
end

local function context(rec)
  local function wrap(lib, fname, check)
    return function(...)
      if check then
        local ok, why = check(...)
        if not ok then warn("[zones] " .. rec.zone .. ": " .. why); return nil end
      end
      local h = rune[lib][fname](...)
      if h then rec.handles[#rec.handles + 1] = h end
      return h
    end
  end
  local function alias_free(name)
    if rune.alias.get(name) then return false, "alias \"" .. name .. "\" exists outside the zone script - not added." end
    return true
  end
  return {
    zone = rec.zone,
    trigger = { regex = wrap("trigger", "regex"), exact = wrap("trigger", "exact"),
                starts = wrap("trigger", "starts"), contains = wrap("trigger", "contains") },
    alias = { exact = wrap("alias", "exact", alias_free), regex = wrap("alias", "regex") },
    timer = { after = wrap("timer", "after"), every = wrap("timer", "every") },
    gmcp = { on = wrap("gmcp", "on") },
    hooks = { on = wrap("hooks", "on") },
    -- its commands in /help (lib/help.lua), gone when it goes
    help = function(name, usage, desc)
      help.add(name, usage, desc)
      rec.handles[#rec.handles + 1] = { remove = function() help.remove(name) end }
    end,
    on_unload = function(fn) rec.unload[#rec.unload + 1] = fn end,
    on_room = function(vnum, fn) rec.rooms[tonumber(vnum)] = fn end,
    keep = function() rec.keep = true end,
  }
end

-- Removes the loaded script; false if it asked to stay
local function unload(force)
  local rec = loaded
  if not rec then return true end
  rec.keep = false
  for _, fn in ipairs(rec.unload) do
    local ok, e = pcall(fn)
    if not ok then util.err("[zones] " .. rec.zone .. " unload: " .. tostring(e)) end
  end
  if rec.keep and not force then return false end
  for _, h in ipairs(rec.handles) do pcall(h.remove, h) end
  loaded = nil
  say("[zones] removed " .. rec.zone)
  return true
end

local function load(zone)
  local chunk, e = loadfile(DIR .. zone .. ".lua")
  if not chunk then util.err("[zones] can't load " .. zone .. ": " .. tostring(e)); return end
  local rec = { zone = zone, handles = {}, unload = {}, rooms = {} }
  loaded = rec
  local ok, err = pcall(chunk, context(rec))
  if not ok then
    util.err("[zones] " .. zone .. ": " .. tostring(err))
    unload(true)
    return
  end
  say("[zones] loaded " .. zone)
end

-- A.on_room: the room you were last in (nil: none since load or login),
-- and an arrival held for a fight's end
local last_room = game.room.num
local held       -- { v, fn }
local rdbg = require("lib.debug").topic("roomscript", "room scripts (A.on_room, the home chores): each arrival, what ran, what was hidden")
local function rlog(s) if rdbg.on then rdbg.log(s) end end
local function run_room(fn, v)
  rlog("room " .. v .. " (" .. tostring(loaded and loaded.zone) .. "): running its script")
  local ok, e = pcall(fn)
  if not ok then util.err("[zones] " .. tostring(loaded and loaded.zone) .. " room " .. v .. ": " .. tostring(e)) end
end
local function arrived()
  local v = game.room.num
  if not v or v == last_room then return end
  local first = last_room == nil
  last_room = v
  local fn = loaded and loaded.rooms[v]
  if not fn then return end
  if first then rlog("room " .. v .. ": first room since load or login - not an arrival, not run"); return end
  if game.state == 8 then
    held = { v = v, fn = fn }
    rlog("room " .. v .. ": arrived fighting - held for the fight's end")
  else run_room(fn, v) end
end

rune.gmcp.on("room.info", function()
  local zone = game.room.zone
  if zone == "" then return end
  if not (loaded and loaded.zone == zone) then
    if loaded and not unload() then arrived(); return end
    if exists(zone) then load(zone) end
  end
  arrived()   -- after a load: the new script's rooms count for this arrival
end, { name = "zones_zone" })

-- A held arrival: run at the fight's end if you're still there
rune.gmcp.on("char.status", function()
  if not held or game.state == 8 then return end
  local h = held
  held = nil
  if game.room.num == h.v then run_room(h.fn, h.v)
  else rlog("room " .. h.v .. ": fight over, but you're in " .. tostring(game.room.num) .. " - dropped") end
end, { name = "zones_room_held" })

help.add("zonescripts", "zonescripts", "the zone scripts, and which one is loaded")
rune.alias.exact("zonescripts", function()
  local names = {}
  local ok, p = pcall(io.popen, 'ls "' .. DIR .. '" 2>/dev/null')
  if not ok or not p then warn("[zones] can't list " .. DIR .. " here."); return end
  for line in p:lines() do
    local z = line:match("^(.+)%.lua$")
    if z and z ~= "loader" then names[#names + 1] = z end
  end
  p:close()
  say("[zones] scripts (loaded only inside their zone): "
    .. (#names > 0 and table.concat(names, ", ") or "none")
    .. (loaded and (" - loaded: " .. loaded.zone) or ""))
end)
