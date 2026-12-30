-- The map's data (require("modules.map.store"); others require("modules.map"),
-- the same table): the Aardwolf room map in Lua - rooms and exits
-- (private/moduledata/map/aard.map). The parts of modules/map/ add to this table:
-- labels.lua (M.labels), edit.lua (the editing calls), plan.lua (map plan).
-- The areas are modules/core/areas/init.lua's. It requires no other module.
--
-- The map file is private/moduledata/map/aard.map. Plain text, one record per line, TAB-separated:
--   R  vnum  area  terrain  data  note  name
--   X  from  to    exit     flags cmds
-- data: 1 no portal, 2 no recall, 3 both. note: the rmsg room message.
-- flags: 2 = avoid. cmds: what to send for the exit, ";"-joined, empty when
-- it's just the exit name. A "#arrive" among the cmds (M.ARRIVE) is never
-- sent: a route through the exit waits there until GMCP reports the exit's
-- room, for exits that take a while (a mobprog moves you) - modules/travel/init.lua.
-- name: plain text, no color codes (title() below).
--
-- Updated from GMCP room.info as you walk:
--   - vnum -1 is skipped
--   - a room not on the map is added; its name, area and terrain are each
--     filled in while empty (a placeholder - an exit's unvisited end - has
--     none), never overwritten (a different name is logged: map renames)
--   - only NEW exits are added, never changed; a destination not on the map
--     becomes a placeholder
--   - a maze room (details contain "maze") gets its name, area and terrain
--     but no exits - GMCP lists every maze exit as -1
-- Saved a minute after a change (checked every 60 s), before /reload, on
-- disconnect, and by "map save". Rooms by vnum and each room's exits by name,
-- so an unchanged map saves byte for byte the same (a diff shows only what
-- changed). Always on.
-- No map file yet: an empty map. One that can't be read, or holds no room,
-- or no folder for it: an error, and neither the map nor anything that
-- requires it loads - an empty map saved over it would lose it.
--
-- For the parts of modules/map/:
--   M.sub(name, fn)    map <name> [rest] calls fn(rest) (modules/map/init.lua's
--                      map command); travel adds route, minimap what a bare
--                      map does
--   M.here_or_ask()    the room you're in, or nil after asking the game for it
--   M.links()          the exits as the route search reads them (below)
--   M.exits_changed()  call it after changing or removing any exit
--   M.show_note()      publish the room's note again (after a change)
-- Data (client/ui/view.lua): map.note, the room's note (rmsg), "" for none -
-- the minimap pane shows it.

local util = require("client.util")
local colors = require("client.ui.colors")

local M = {}

M.file = util.moduledata("map") .. "/aard.map"
M.rooms = {}        -- vnum -> { area, terrain, data, note, name, exits = { [exit] = { to, flags, cmds } } }
M.count = 0
M.here = nil        -- current vnum
M.dirty = false
M.ARRIVE = "#arrive"   -- in an exit's cmds: wait for its room (above)

-- map <name>: modules/map/init.lua's command
M.subs = {}
function M.sub(name, fn) M.subs[name] = fn end

-- The exits routes may take (not avoided, to a room on the map), in flat
-- lists, for the route search (modules/travel/init.lua):
--   out[vnum]  { to, exit name, to, exit name, ... }
--   into[vnum] { from, exit name, from, exit name, ... }   nil: none
-- Made at load, and at the first M.links() after M.exits_changed(); an exit
-- GMCP adds as you walk is added to it (link). A room with no list is new:
-- no exits yet
local out, into
local no_room = {}   -- vnum -> true: an exit leads there, but the map has no such room
local function link(from, name, to)
  local a = out[from]
  if not a then a = {}; out[from] = a end
  local n = #a
  a[n + 1], a[n + 2] = to, name
  a = into[to]
  if not a then a = {}; into[to] = a end
  n = #a
  a[n + 1], a[n + 2] = from, name
end
function M.links()
  if not out then
    out, into, no_room = {}, {}, {}
    local rooms = M.rooms
    for v, r in pairs(rooms) do
      for name, e in pairs(r.exits) do
        if not rooms[e.to] then no_room[e.to] = true
        elseif e.flags ~= "2" then link(v, name, e.to) end
      end
    end
  end
  return out, into
end
function M.exits_changed() out, into = nil, nil end

function M.load()
  local t0 = os.clock()
  local fh, err, code = io.open(M.file, "r")
  if not fh then
    err = tostring(err)
    local dir = util.moduledata("map")
    if not util.dir_exists(dir) then
      error("[map] not loaded: the folder " .. dir .. " doesn't exist (mkdir -p it), then /reload.", 0)
    elseif code == 2 or err:lower():find("no such file", 1, true) then
      util.say("[map] no map file yet - starting an empty map.")
      return
    end
    error("[map] not loaded: can't read " .. M.file .. ": " .. err .. " - fix it, then /reload.", 0)
  end
  -- One pattern per line, captures straight into the room or exit - no
  -- table per line (1.7x faster than splitting on tabs, measured). A
  -- missing field reads as ""
  local rooms, n, x = {}, 0, 0
  local match, sub = string.match, string.sub
  for line in fh:lines() do
    local k = sub(line, 1, 2)
    if k == "X\t" then
      local from, to, exit, rest = match(line, "^X\t(%d+)\t(%-?%d+)\t([^\t]*)(.*)$")
      local r = from and rooms[tonumber(from)]
      if r then
        local flags, cmds = match(rest, "^\t?([^\t]*)\t?([^\t]*)")
        r.exits[exit] = { to = tonumber(to), flags = flags, cmds = cmds }
        x = x + 1
      end
    elseif k == "R\t" then
      local v, area, terrain, data, note, name =
        match(line, "^R\t(%d+)\t([^\t]*)\t?([^\t]*)\t?([^\t]*)\t?([^\t]*)\t?([^\t]*)")
      if v then
        rooms[tonumber(v)] = { area = area, terrain = terrain, data = data, note = note,
                               name = name, exits = {} }
        n = n + 1
      end
    end
  end
  fh:close()
  if n == 0 then
    error("[map] not loaded: " .. M.file .. " holds no rooms - put a good copy back (or delete it for an empty map), then /reload.", 0)
  end
  M.rooms, M.count, M.dirty = rooms, n, false
  M.exits_changed()
  M.links()   -- made here, so the first route after a load doesn't wait for it
  util.say(string.format("[map] %d rooms, %d exits loaded in %.2f s",
    n, x, os.clock() - t0))
end
M.load()   -- before anything below is registered: it may fail

local function clean(s)
  return (tostring(s or ""):gsub("[\t\r\n]", " "))
end

-- A room title from the game as the map keeps it: no color codes (an
-- immortal's colored title isn't saved, and a colored one compares the same
-- as plain). Used by room.info, for a new room's title and the rename
-- check; the file has none.
-- colors.strip takes ANSI escapes (ESC[...m) only; whether the game ever
-- sends Aardwolf @-codes in a GMCP name isn't known, and an @ can be a real
-- character, so those are left alone
local function title(s) return clean(colors.strip(tostring(s or ""))) end

function M.save()
  local vnums = {}
  for v in pairs(M.rooms) do vnums[#vnums + 1] = v end
  table.sort(vnums)
  local ok = util.write_file(M.file, function(fh)
    local names = {}   -- one room's exit names, sorted: the file comes out the same every save
    for _, v in ipairs(vnums) do
      local r = M.rooms[v]
      local ok, err = fh:write(table.concat({ "R", v, clean(r.area), clean(r.terrain), clean(r.data),
                                              clean(r.note), clean(r.name) }, "\t"), "\n")
      if not ok then return nil, err end
      for i = #names, 1, -1 do names[i] = nil end
      for name in pairs(r.exits) do names[#names + 1] = name end
      table.sort(names)
      for _, name in ipairs(names) do
        local e = r.exits[name]
        ok, err = fh:write(table.concat({ "X", v, e.to, clean(name), clean(e.flags), clean(e.cmds) }, "\t"), "\n")
        if not ok then return nil, err end
      end
    end
    return true
  end, "[map]")
  if ok then M.dirty = false end
  return ok
end

local function placeholder(v)
  local r = { area = "", terrain = "", data = "", note = "", name = "", exits = {} }
  M.rooms[v] = r
  M.count = M.count + 1
  M.dirty = true
  if no_room[v] then M.exits_changed() end   -- exits to it count now
  return r
end
-- Room v on the map, unvisited if it wasn't there (map plan import)
function M.ensure(v) return M.rooms[v] or placeholder(v) end

-- A named room whose name GMCP now sends differently (the map keeps what
-- the game sent first). Never changed
-- here - a line in private/moduledata/map/mapnames.log, beside the map, once per room per
-- session: date, vnum, area, the map's name, the game's, TAB-separated.
-- "map renames" lists them, "map renames apply" takes them (below).
-- Color doesn't count: the game's name is compared without it (title()).
-- Cost: one string compare per room.info (two gsubs only when they differ)
M.names_log = util.moduledata("map") .. "/mapnames.log"
local name_logged = {}   -- vnum -> the game's name logged this session
local function check_name(v, r, sent)
  if sent == nil or sent == r.name then return end
  sent = title(sent)
  if sent == "" or sent == r.name or name_logged[v] == sent then return end
  name_logged[v] = sent
  util.append_file(M.names_log, table.concat({ os.date("%Y-%m-%d %H:%M"), v, r.area, r.name, sent }, "\t"), "[map]")
end

-- The same for the area: a different area GMCP sends is only
-- logged, in private/moduledata/map/mapareas.log - date, vnum, the map's area, the game's,
-- the room's name. Its own file: mapnames.log's lines are read back by
-- map renames. Cost: one string compare per room.info
M.areas_log = util.moduledata("map") .. "/mapareas.log"
local area_logged = {}   -- vnum -> the game's area logged this session
local function check_area(v, r, sent)
  if r.area == "" or sent == nil or sent == r.area then return end
  sent = clean(sent)   -- only when it differs
  if sent == "" or sent == r.area or area_logged[v] == sent then return end
  area_logged[v] = sent
  util.append_file(M.areas_log, table.concat({ os.date("%Y-%m-%d %H:%M"), v, r.area, sent, r.name }, "\t"), "[map]")
end

function M.room_info(d)
  local v = tonumber(d.num)
  if not v or v == -1 then return end
  M.here = v
  local r = M.rooms[v] or placeholder(v)
  -- Each empty field filled on its own (a named room with no terrain or
  -- area gets them); a set one is never overwritten
  local filled = false
  if r.name == "" then r.name = title(d.name); filled = true
  else check_name(v, r, d.name) end   -- a different name: logged for map renames
  if r.area == "" then r.area = clean(d.zone); filled = true
  else check_area(v, r, d.zone) end   -- a different area: logged in mapareas.log
  if r.terrain == "" then r.terrain = clean(d.terrain); filled = true end
  if filled then M.dirty = true end
  M.in_maze = tostring(d.details or ""):find("maze", 1, true) ~= nil
  if M.in_maze then return end
  if type(d.exits) ~= "table" then return end
  for dir, dest in pairs(d.exits) do
    local to = tonumber(dest)
    if to and to ~= -1 and not r.exits[dir] then
      r.exits[dir] = { to = to, flags = "", cmds = "" }
      if not M.rooms[to] then placeholder(to) end
      if out then link(v, dir, to) end
      M.dirty = true
    end
  end
end

-- The note of the room you're in, for the minimap pane: published at each
-- room.info and after a change
local view = require("client.ui.view")
local V = view.provides("aard.map", "the map's own facts about the room you're in", {
  ["map.note"] = { "text", "the room's note (rmsg, map edit note), \"\" for none" },
})
function M.show_note()
  local r = M.here and M.rooms[M.here]
  V.set("map.note", r and r.note or "")
  V.publish()
end

-- debug rooms: each GMCP room.info and room.wrongdir as it comes - what
-- the game's "run" sends (one room.info per room - seen live)
local dbg = require("client.debug").topic("rooms", "each GMCP room.info (vnum, zone, name) and room.wrongdir as it comes")

rune.gmcp.on("room.info", function(d)
  if type(d) ~= "table" then return end
  if dbg.on then dbg.log(tostring(d.num) .. " " .. tostring(d.zone) .. " " .. colors.strip(tostring(d.name))) end
  M.room_info(d)
  M.show_note()
end, { name = "aard_mapper" })
rune.gmcp.on("room.wrongdir", function(d)
  if dbg.on then dbg.log("wrongdir " .. (type(d) == "table" and tostring(d.dir or d[1]) or tostring(d))) end
end, { name = "aard_mapper_wrongdir" })

rune.timer.every(60, function()
  if M.dirty then M.save() end
end, { name = "aard_map_save" })

-- Also saved before /reload and when the connection closes, so a change
-- inside the minute isn't lost
rune.hooks.on("reloading", function()
  if M.dirty then M.save() end
end, { name = "aard_map_save_reload" })
rune.hooks.on("disconnected", function()
  if M.dirty then M.save() end
end, { name = "aard_map_save_disconnect" })

-- map save
function M.save_now()
  if M.save() then util.say("[map] saved, " .. M.count .. " rooms.") end
end

-- The room you're in, or nil (and asked for) if GMCP hasn't said yet
function M.here_or_ask()
  if not M.here then
    util.warn("[map] the game hasn't reported your room yet - asking for it; try again in a moment.")
    rune.gmcp.send("request room")
  end
  return M.here
end

return M
