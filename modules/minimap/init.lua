-- The minimap (require("modules.minimap")): what the minimap pane shows,
-- as data (display/minimap.lua draws it). Not drawn from a map file: with
-- "tags map" on, the game sends its own ASCII map with every room, between
-- <MAPSTART> and <MAPEND>. The lines
-- in between are hidden from the main output and kept, colors and all, by
-- one Rune span trigger (nothing looks at other lines).
-- Data (client/ui/view.lua):
--   map.block   the last block: { name = rows, map = rows, exits = row or
--               nil }, raw (the game's colors; a color left on at a line's
--               end put in front of the next):
--                 name: every line before the first whitespace-only one
--                   (the game wraps a long name onto a second line, then
--                   sends blank lines)
--                 map: the rest as sent, its own blank lines too, moved
--                   so your # is on the map area's middle row (build_map):
--                   rows above that cut, blank ones added when there are
--                   too few; at most the pane's rows (screen.size)
--                 exits: the [ Exits: ... ] line
--   map.word    RUNNING / FIGHTING / DARKNESS in place of the map; nil: the map
-- The room's note (map.note) is modules/map's; a bare map is this module's
-- (map.otherwise, below).
-- The header (zone | vnum) is modules/core/game/init.lua's room.zone and room.num.
-- Running: a run - the game's run, runto - sends no
-- map block for the rooms it passes, while GMCP room.info still comes for
-- every room, so the map stood still under a changing header. The rule:
-- a room.info while GMCP char.status says running (state 12) shows the
-- header and RUNNING in place of the map; every map block draws the map.
-- Checked live (debug minimap): rt, g's runto, run 5s, a plain
-- 5s and run 10w all went to 12 - just after the first room passed (it
-- shows the last map a moment) - and back to 3 around the arrival's map
-- block; plain steps, g home and looks never did. It replaced a guess (a
-- room.info with no map block since the last one), which a look in the
-- dark, then heighten, set off while standing still. A run that ends with
-- no room shown (a fight, a wall, "Too many run errors.") leaves RUNNING
-- up: a failed step or the fight's end asks for a map (minimap_stale below).
-- Cost: nothing per line - one state read at each room.info.

local util = require("client.util")
local colors = require("client.ui.colors")
local game = require("modules.core.game")       -- the room's zone and vnum
local tags = require("modules.core.tags")       -- the map's tag options on
local view = require("client.ui.view")       -- fighting and state changes (aard.char)
local screen = require("client.ui.screen")   -- the pane's rows: the most map rows kept
local map = require("modules.map")   -- what a bare map does (map.otherwise)
local log = require("client.log")    -- /log minimap: each block into an open log

local minimap = {}
-- The most map rows kept: the minimap pane's height now (none known yet:
-- all of them)
local function max_rows()
  local rows = screen.size("minimap")
  return rows and rows > 0 and rows or math.huge
end

local V = view.provides("aard.minimap", "the game's map block, and what the minimap shows in its place", {
  ["map.block"] = { "record", "the last map block: name (rows), map (rows), exits (a row or nil) - raw, the game's colors; room: the vnum room.info last named as it came (its room)" },
  ["map.word"]  = { "text",   "RUNNING, FIGHTING or DARKNESS in place of the map; nil: the map" },
})

local map_buf = {}   -- { raw = ..., clean = ... } for each line of the block
local show_next = false   -- the next block answers a map you typed: show it
local quiet_next = false  -- the next block answers the login map: hide a blank after it
local dark = false        -- in a room you can't see: DARKNESS until the next block

local function blank(line) return util.blank(line.clean) end

-- The last color code in a raw line, or nil if it has none. The game sets
-- a color once and lets it run on into the next line, as a terminal would
-- (a wrapped room name's second line has no code of its own) - so the
-- color still on at the end of one line is put in front of the next
local last_sgr = colors.last

-- A word in place of the map (RUNNING when running, FIGHTING when a fight
-- broke the run, DARKNESS in a room you can't see)
local stale = false   -- RUNNING or FIGHTING is up: no map block for this room yet
local block_seen = false   -- a map block came since the last room.info
local map_num   -- the room whose map is shown; nil while a word is up
local parts     -- the last block (map.block)
local function show_word(word)
  stale, map_num = word ~= "DARKNESS", nil
  V.set("map.word", word)
  V.publish()
end

-- debug minimap: the run check, in the order things come - each state
-- change, each map block (its room name) and each room.info with the
-- state then and what it drew (map or RUNNING). Made to check state 12
-- (the header note); kept for when the minimap looks wrong
local dbg = require("client.debug").topic("minimap", "the run check: state changes, map blocks, each room.info and what it drew")

-- The map area: the pane's rows less MAP_ABOVE (the header, the name and
-- the note's 2 rows) and MAP_BELOW (the exits line and the bottom row),
-- from display/minimap.lua's layout: change them with it
local MAP_ABOVE, MAP_BELOW = 4, 2
local ME_CODE = colors.game.me .. "#"   -- your #: its color code, then it

-- The map block, split once, at the block: the room name, the map and the
-- exits row
local function build_map()
  local lines = map_buf
  local i, n = 1, #lines
  while i <= n and blank(lines[i]) do i = i + 1 end
  local p = { name = {}, map = {} }
  -- the room name: up to the first whitespace-only line
  local carry = ""
  while i <= n and not blank(lines[i]) do
    local raw = carry .. lines[i].raw
    carry = last_sgr(raw) or carry
    p.name[#p.name + 1] = raw
    i = i + 1
  end
  -- the exits line, if any, is the last non-blank line
  local last = n
  while last >= i and blank(lines[last]) do last = last - 1 end
  -- its room: the one room.info last named - it comes before the block
  -- (debug minimap logs: {rname}, room.info, the block)
  p.room = game.room.num
  if last >= i and lines[last].clean:match("^%s*%[ Exits:") then
    p.exits = lines[last].raw
    last = last - 1
  end
  while last >= i and blank(lines[last]) do last = last - 1 end
  -- the map, moved so your # is on the map area's middle row (16 rows:
  -- 7 above it, 8 below). The game pads the map's top to keep your # on
  -- one row, but counted from the block's top, name lines included, and
  -- the name is shown on one row here (seen live: the dot a row higher
  -- under 13103's 2-line name), so the map is placed by the # itself,
  -- not by a count of blank lines. Rows above the start are cut (their
  -- colors still carry on), blank ones added when the game sent too few.
  -- No # (or the pane's size not known yet): the map as sent.
  -- Cost: a plain find per row down to your #
  local me
  for k = i, last do
    if lines[k].raw:find(ME_CODE, 1, true) then me = k; break end
  end
  local rows = screen.size("minimap")
  if me and rows and rows > 0 then
    local start = me - (math.floor((rows - MAP_ABOVE - MAP_BELOW + 1) / 2) - 1)
    if start > i then
      for k = i, start - 1 do carry = last_sgr(carry .. lines[k].raw) or carry end
      i = start
    else
      for _ = 1, i - start do p.map[#p.map + 1] = "" end
    end
  end
  local H = max_rows()
  for k = i, last do
    if #p.map >= H then break end
    local raw = carry .. lines[k].raw
    carry = last_sgr(raw) or carry
    p.map[#p.map + 1] = raw
  end
  parts = p
  V.set("map.block", p)
end

-- The map shown: no word
local function show_map()
  V.set("map.word", nil)
  V.publish()
end

-- No redraw when the state leaves 12: run 10w's state went back before
-- its map block came, so a redraw then showed the start room's map a moment.
-- Run when aard.char's state changes, not on each char.status (two state
-- numbers modules/core/game/init.lua has no name for both read "?": a change between
-- them isn't logged)
local prev_state
view.subscribe("state", function()
  if not dbg.on then return end
  local s = game.state
  if s == prev_state then return end
  dbg.log("state " .. tostring(prev_state) .. " -> " .. tostring(s))
  prev_state = s
end)

-- The block is one Rune span, <MAPSTART> to <MAPEND>, all of it hidden
-- (gag): the action runs once at <MAPEND> with its lines. A block that
-- answers a typed map is echoed to the main output as well.
-- Cut short: Rune closes every open span when local output or a send
-- comes while a server line is only partly in (session/inbound.go,
-- finishPartialLine) - an arrival's room.info messages, mid-block, now and
-- then (seen live: the box's bottom and <MAPEND> in the main output). A
-- span without <MAPEND> turns on map_tail, which hides the rest up to
-- <MAPEND>, adds it, and draws again. Cost: none per line - map_tail is
-- off except after a cut
local map_tail
local tail = nil   -- { show, quiet, n } while map_tail runs
local TAIL_MAX = 120

local function map_done(show, quiet)
  if show then
    for _, l in ipairs(map_buf) do rune.echo(l.raw) end
  elseif quiet then
    util.eat_blanks("<MAPEND>")
  end
  if not show then log.minimap(map_buf, game.room.num) end   -- a shown one is logged as echoed
  dark, stale, block_seen = false, false, true
  build_map()
  show_map()
  map_num = game.room.num
  if dbg.on then
    dbg.log("map block: " .. util.trim(colors.strip(parts.name[1] or "?")) .. " (state " .. tostring(game.state) .. ")")
  end
end

map_tail = rune.trigger.starts("", function(_, ctx)
  local t = tail
  if not t then map_tail:disable(); return end
  local clean = ctx.line:clean()
  t.n = t.n + 1
  if clean ~= "<MAPEND>" then
    map_buf[#map_buf + 1] = { raw = ctx.line:raw(), clean = clean }
    if t.n < TAIL_MAX then return false end
  end
  tail = nil
  map_tail:disable()
  if dbg.on then dbg.log("map block: cut short, " .. t.n .. " more lines taken") end
  map_done(t.show, t.quiet)
  return false
end, { name = "minimap_tail", priority = 10 })
map_tail:disable()

rune.trigger.exact("<MAPSTART>", function(_, ctx)
  local lines = ctx.lines
  map_buf = {}
  local ended = false
  for i = 2, #lines do
    local clean = lines[i]:clean()
    if clean ~= "<MAPEND>" then map_buf[#map_buf + 1] = { raw = lines[i]:raw(), clean = clean }
    else ended = true end
  end
  local show, quiet = show_next, quiet_next and not show_next
  show_next, quiet_next = false, false
  if not ended then
    tail = { show = show, quiet = quiet, n = 0 }
    map_tail:enable()
    return
  end
  map_done(show, quiet)
end, { name = "aard_map", priority = 10, gag = true, span = { to = "^<MAPEND>$", max = 120 } })

-- A room you can't see (heighten senses off) shows "You see nothing but
-- darkness..." and sends no map block (seen live), so the last
-- room's map stayed up. That line blanks the pane to DARKNESS until the
-- next map block; a room.info in between keeps DARKNESS
rune.trigger.regex("^You see nothing but darkness\\.\\.\\.\\s*$", function()
  dark = true
  if dbg.on then
    dbg.log(string.format("darkness line in %s %s (state %s)", tostring(game.room.num),
      tostring(game.room.name), tostring(game.state)))
  end
  if game.state ~= 12 then show_word("DARKNESS") end
end, { name = "minimap_dark" })

-- The header and note come from GMCP room.info, which can arrive after the
-- map block: drawn again then, so they never show the room you just left
-- (modules/core/game/init.lua has stored it already). Running (state 12): RUNNING
-- Fighting (state 8) with no block since the last room.info: FIGHTING. A
-- fight that breaks a run on its first step (seen live: 3 to 8,
-- no 12, two room.info at 8 and no map block) drew the new header over the
-- old map. If the block comes after its room.info (a plain step into an
-- aggressive mob), it replaces FIGHTING with the map at once. Nothing is
-- sent mid-fight (a command can queue and disrupt the fight);
-- the fight's end asks for the map (minimap_stale_fight).
-- A look mid-fight sends room.info but no map block (seen live:
-- the second look in a fight blanked the map) - the same room as the map
-- shown, so the pane is left as it is. A room with no vnum (-1) never
-- counts as the same
-- A run that ends where you are (10s with one room south, then a wall -
-- seen live, debug minimap): that room's room.info came at 3,
-- no map block, state 12, the failed steps, then its room.info again at 12
-- - and RUNNING stayed up. A moving run always reports a new room: the same
-- room twice in a row at 12 with no block since means the run stopped
-- here - a silent map instead of RUNNING. Cost: a compare per room.info,
-- a flag per room.wrongdir
-- A run that never leaves (5e straight into a wall - seen live,
-- debug minimap): the three failed steps came before state 12, then
-- "Too many run errors.", then one room.info at 12 for the room whose map
-- was already shown - and RUNNING stayed up. A room.info at 12 for the
-- room on screen keeps its map: a moving run's always names a new room
-- Only a failed step between the two counts (seen live, debug
-- minimap: a moving run's room.info can come twice for one room - 878 mid
-- run, 28804 at a walk's start - and the silent map's reply came at the
-- run's end as a second block, its blank lines shown). Stopped runs seen
-- live had their failed steps (room.wrongdir) in between
local last_info   -- the previous room.info's vnum
local wrongdir = false   -- a room.wrongdir since the last room.info
rune.gmcp.on("room.info", function()
  local s, num = game.state, game.room.num
  local same = num ~= nil and num ~= -1 and num == map_num
  local fresh = block_seen
  block_seen = false
  local repeated = num ~= nil and num ~= -1 and num == last_info and wrongdir
  last_info, wrongdir = num, false
  if s == 12 and repeated and not fresh then
    if dbg.on then dbg.log(string.format("room.info %s again at 12 after a failed step, no block: the run stopped here - silent map", tostring(num))) end
    minimap.refresh()
    return
  end
  local fighting = s == 8 and not fresh and not same
  local word = s == 12 and not same and "RUNNING" or dark and "DARKNESS" or fighting and "FIGHTING" or nil
  local keep = not word and same and not fresh   -- the map shown is already this room's
  if dbg.on then
    dbg.log(string.format("room.info %s %s (state %s) -> %s", tostring(num),
      tostring(game.room.name), tostring(s), word or keep and "kept" or "map"))
  end
  if word then
    show_word(word)
  elseif parts and not keep then
    show_map()
    map_num = num
  end
end, { name = "minimap_room" })

-- A bare map (or one the map module doesn't know, "map 3"): the game's
-- map, shown in the main output too - the minimap takes every map block,
-- so a typed map showed nothing
map.otherwise(function(args)
  show_next = true
  rune.send_raw(args ~= "" and ("map " .. args) or "map")
end)

-- At login and after a /reload, a silent map: the pane is filled straight
-- away, not at your first move (the game sends the map only with a room).
-- Its block is hidden as every one is, and a blank line after it with it
-- (a guess - the bare map reply's shape isn't seen yet; nothing if none)
function minimap.refresh()
  quiet_next = true
  rune.send_raw("map")
end
-- The block and the name and exits in it, on before the refresh's map
tags.enable("map", "mapnames", "mapexits")
game.on_login(minimap.refresh)

-- A run that stops with no room shown leaves RUNNING up (seen live: a run
-- stopped at a lamia, and the steps typed after it hit a
-- wall). The rule: with RUNNING up, a failed step
-- asks for a silent map - by GMCP room.wrongdir, not the wall's text (each
-- failed step of a run sends one: 2n into a wall, seen live). Not
-- counted to the game's three ("Too many run errors."): the first one does
-- it, and the next room.info at 12 brings RUNNING back if the run goes on.
-- Cost: one flag check per room.wrongdir
rune.gmcp.on("room.wrongdir", function()
  wrongdir = true
  if not stale or game.state == 8 then return end   -- mid-fight: the fight's end asks
  stale = false
  if dbg.on then dbg.log("room.wrongdir with RUNNING up: silent map") end
  minimap.refresh()
end, { name = "minimap_stale" })

-- A fight that breaks a run ("Your journey was broken by the need to
-- defend yourself.", seen live) sends no map block. RUNNING up
-- when the fight starts (12 to 8) becomes FIGHTING. Nothing is sent during
-- the fight (a command can queue and disrupt it):
-- the moment it ends (8 to anything else), still no block, a silent map.
-- Run when aard.char's fighting changes (modules/core/game/init.lua's char.status
-- handler publishes it), not on each char.status
local fight_prev
view.subscribe("fighting", function()
  local s, was = game.state, fight_prev
  fight_prev = s
  if stale and s == 8 and was ~= 8 then
    show_word("FIGHTING")
  elseif stale and was == 8 and s ~= 8 then
    if dbg.on then dbg.log("fight over (8 -> " .. tostring(s) .. ") with the pane stale: silent map") end
    minimap.refresh()
  end
end)

return minimap
