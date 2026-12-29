-- Areas (require("modules.core.areas")): what the game's areas are, and
-- their scripts.
-- An area's zone is the short key GMCP sends with each room ("soh",
-- "amazon") - what the map stores and scripts are named by; its name is the
-- game's full one ("The School of Horror"), what quests and campaigns give.
-- One name to one zone, except soh and sohtwo, which share theirs.
--   areas.data             zone -> { name, kw, from, to, lock } (modules/core/areas/data.lua,
--                          from the game's "areas keywords")
--   areas.zone_of(name)    the zone of a full name
--   areas.same_area(z1, z2)  the same zone, or zones sharing a name
--   areas.area_zones(zone) the zones of zone's area: itself and any sharing its name
--   areas.area_label(zone) its full name, else the zone
--
-- Zone scripts: areas/<zone>/<zone>.lua exists only while
-- you're in that GMCP zone - read when you enter it, removed when you leave.
-- So a zone's triggers and aliases cost nothing elsewhere, and can't take
-- a line from anything else there. No list to keep: the file's name is the
-- zone's (areas/geniewish/geniewish.lua for zone geniewish). A zone's
-- folder holds anything else it needs too (blackclaw/process.lua).
-- A script is a chunk that gets one argument, A - the same calls as rune.*,
-- every one recorded so leaving the zone removes it:
--   A.trigger.regex/exact/starts/contains, A.alias.exact/regex,
--   A.timer.after/every, A.gmcp.on, A.hooks.on
--   A.help(name, usage, desc)  a command of the script's in /help
--                    (client/help.lua) while the script is loaded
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
--. Cost: one table lookup per
--                    room while the script is loaded
-- A zone script's alias may not reuse a name that exists outside it: Rune keys
-- aliases by name, so it would replace that one, and removing it would
-- delete it. Such a name is refused with a warning.
-- A command that has to work from elsewhere ("bcc find"), or data other
-- modules need (soh's keywords), goes in the zone's init.lua instead: a
-- module like any other, listed in private/playerdata/modules.lua
-- ("areas.blackclaw").
-- What it knows about its mobs it registers here, and quest, campaign and
-- target ask without naming it. Each lookup is fn(mob, zone); the first
-- answer wins, and none registered means nil:
--   areas.add_mob_room(fn)       a mob's room number (the info pane's "(MAZE 23)")
--   areas.mob_room(mob, zone)
--   areas.add_mob_keyword(fn)    a mob's keyword to target it by (a zone
--   areas.mob_keyword(mob, zone)   with hidden keywords)
--   zonescripts   the scripts there are, and which one is loaded
-- Requires the libraries and game only; zone scripts require whatever they use.
local util = require("client.util")
local game = require("modules.core.game")   -- the zone you're in
local help = require("client.help")   -- a zone script's commands, while it's loaded

local areas = {}

-- The data -----------------------------------------------------------------

areas.data = util.load_data(rune.config_dir .. "/modules/core/areas/data.lua") or {}

-- A full name, lowercased -> its zone; and -> its zones, for a name more
-- than one zone shares (soh and sohtwo: GMCP and the quest give only the name)
local zone_by_name, zones_by_name = {}, {}
for zone, a in pairs(areas.data) do
  if a.name then
    local k = a.name:lower()
    zone_by_name[k] = zone
    zones_by_name[k] = zones_by_name[k] or {}
    table.insert(zones_by_name[k], zone)
  end
end

function areas.area_zones(zone)
  local a = areas.data[zone]
  return a and a.name and zones_by_name[a.name:lower()] or { zone }
end

function areas.same_area(z1, z2)
  if z1 == z2 then return true end
  local a, b = areas.data[z1 or ""], areas.data[z2 or ""]
  return a ~= nil and b ~= nil and a.name ~= nil and a.name == b.name
end

function areas.zone_of(name) return zone_by_name[(name or ""):lower()] end

function areas.area_label(zone)
  local a = areas.data[zone]
  return a and a.name or zone or "?"
end

-- Mob rooms ---------------------------------------------------------------

local function lookups()
  local fns = {}
  local function add(fn) fns[#fns + 1] = fn end
  local function ask(mob, zone)
    if not (mob and zone) then return nil end
    for i = 1, #fns do
      local r = fns[i](mob, zone)
      if r then return r end
    end
  end
  return add, ask
end
areas.add_mob_room, areas.mob_room = lookups()
areas.add_mob_keyword, areas.mob_keyword = lookups()

-- The scripts --------------------------------------------------------------

local say, warn = util.say, util.warn

-- A zone's script: private/areas/<zone>/<zone>.lua (yours, not
-- shared) first, else areas/<zone>/<zone>.lua; nil if neither
local DIRS = { util.private .. "/areas/", rune.config_dir .. "/areas/" }
local function script(zone)
  if not zone:match("^[%w_-]+$") then return nil end
  for _, dir in ipairs(DIRS) do
    local path = dir .. zone .. "/" .. zone .. ".lua"
    local f = io.open(path, "r")
    if f then f:close(); return path end
  end
end
local loaded      -- { zone, handles, unload, keep } or nil

-- Rune takes this folder off package.path once init.lua has run, and a
-- script loads later: the path as it is now, back for as long as a script
-- loads, so it can require any module. One it's the first to require stays
-- loaded after you leave, as every module does
local PATH = package.path

local function exists(zone) return script(zone) ~= nil end

local function context(rec)
  local function wrap(lib, fname, check)
    return function(...)
      if check then
        local ok, why = check(...)
        if not ok then warn("[areas] " .. rec.zone .. ": " .. why); return nil end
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
    -- its commands in /help (client/help.lua), gone when it goes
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
    if not ok then util.err("[areas] " .. rec.zone .. " unload: " .. tostring(e)) end
  end
  if rec.keep and not force then return false end
  for _, h in ipairs(rec.handles) do pcall(h.remove, h) end
  loaded = nil
  say("[areas] removed " .. rec.zone)
  return true
end

local function load(zone)
  local path = script(zone)
  local chunk, e
  if path then chunk, e = loadfile(path) else e = "no script" end
  if not chunk then util.err("[areas] can't load " .. zone .. ": " .. tostring(e)); return end
  local rec = { zone = zone, handles = {}, unload = {}, rooms = {} }
  loaded = rec
  local was = package.path
  package.path = PATH
  local ok, err = pcall(chunk, context(rec))
  package.path = was
  if not ok then
    util.err("[areas] " .. zone .. ": " .. tostring(err))
    unload(true)
    return
  end
  say("[areas] loaded " .. zone)
end

-- A.on_room: the room you were last in (nil: none since load or login),
-- and an arrival held for a fight's end
local last_room = game.room.num
local held       -- { v, fn }
local rdbg = require("client.debug").topic("roomscript", "room scripts (A.on_room, the home chores): each arrival, what ran, what was hidden")
local function rlog(s) if rdbg.on then rdbg.log(s) end end
local function run_room(fn, v)
  rlog("room " .. v .. " (" .. tostring(loaded and loaded.zone) .. "): running its script")
  local ok, e = pcall(fn)
  if not ok then util.err("[areas] " .. tostring(loaded and loaded.zone) .. " room " .. v .. ": " .. tostring(e)) end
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
  local seen = {}
  for _, dir in ipairs(DIRS) do
    local ok, p = pcall(io.popen, 'ls "' .. dir .. '" 2>/dev/null')
    if ok and p then
      for line in p:lines() do
        if not seen[line] and exists(line) then seen[line] = true; names[#names + 1] = line end
      end
      p:close()
    end
  end
  table.sort(names)
  say("[areas] scripts (loaded only inside their zone): "
    .. (#names > 0 and table.concat(names, ", ") or "none")
    .. (loaded and (" - loaded: " .. loaded.zone) or ""))
end)

return areas
