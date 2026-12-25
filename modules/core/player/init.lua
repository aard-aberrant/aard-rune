-- Your player data (require("modules.core.player")): the files in
-- private/playerdata/, read once each, at first use - /reload after an edit.
-- characters/<name>/ is your character (its name as GMCP char.base spells
-- it, lowercased): character.lua (home, bags, consumables, worn items, and
-- a section per module for what only that module reads: align = { ... }),
-- and its gear's files - eqsets, weapons, portals (item ids are one
-- character's). classes.lua has a section per subclass (attacks, su,
-- heal ...); modules.lua and affects.lua are player-wide.
-- private-examples/playerdata/ has each file, with every key and what uses
-- it. The password stays in private/moduledata/login/credentials.txt.
--   player.get(key [, who])  your character's value, or nil - with who
--                            ("[aln]"), a missing one is warned about. A
--                            module's section is a table: player.get("align")
--   player.class([sub])      that subclass's table in classes.lua (default:
--                            the one playing now), or nil. A section may
--                            have level brackets: [1] = { ... }, [101] =
--                            { ... } - the result is its plain keys, then
--                            each bracket at or below your level (GMCP
--                            char.status level) in order, a higher one's
--                            key replacing a lower's (a table whole). Level
--                            not known yet: every bracket. Built once per
--                            subclass and level, kept
--   player.fill(text)        {key} -> its value (a string; {heal.item} a
--                            table's field); nil, key after a warning if
--                            one's missing. /alias fills with it
--                            (client/alias's filler)
--   player.data(file)        playerdata/<file>.lua's table, read once; missing or
--                            broken: {}, and said once (below)
--   player.broken(file)      why playerdata/<file>.lua is there but can't be
--                            read, or nil. A module that rewrites one refuses
--                            while it's broken (eq)
--   player.mine_broken(file) the same for characters/<name>/<file>.lua
--   player.mine(file)        characters/<name>/<file>.lua's, the same way; {}
--                            (not kept) before the character is known - a
--                            fresh start before login: read it at use
--   player.mine_path(file)   that file's path, nil before login (eqsave)
--   player.name()            the character, or nil before login
-- Each module reads what it needs here, when it needs it.
-- Cost: nothing per line; a lookup per use.

local util = require("client.util")
local game = require("modules.core.game")   -- the character's name, the subclass

local P = {}
local DIR = util.private .. "/playerdata/"

local function path(file) return DIR .. file .. ".lua" end

-- A file missing or broken is said once, where you can see it: a module
-- reads its file while loading, when the main pane is cleared and nothing
-- shows, so until SHOW_AFTER s after this loads the line waits (as
-- init.lua's load report does); after that it's said at once. The module
-- gets {} and does without
local SHOW_AFTER = 3
local showing, waiting = false, {}
local function problem(msg, show)   -- show: util.warn or util.err
  if showing then show(msg) else waiting[#waiting + 1] = { msg, show } end
end
rune.timer.after(SHOW_AFTER, function()
  showing = true
  for _, w in ipairs(waiting) do w[2](w[1]) end
  waiting = {}
end)

local loaded = {}
local broken = {}   -- file -> why it can't be read
function P.broken(file)
  P.data(file)
  return broken[file]
end
-- example: the private-examples file to name when it's missing (default file)
function P.data(file, example)
  local t = loaded[file]
  if t then return t end
  local full, shown = path(file), "private/playerdata/" .. file .. ".lua"
  local err, missing
  t, err, missing = util.read_data(full)
  if missing then
    problem("[player] " .. shown .. " is missing - private-examples/playerdata/"
      .. (example or file) .. ".lua is a start.", util.warn)
  elseif not t then
    broken[file] = "[player] can't load " .. shown .. ": " .. err .. " - fix it, then /reload."
    problem(broken[file], util.err)
  end
  t = t or {}
  loaded[file] = t
  return t
end

-- The character: game's name once char.base came, else the one kept over
-- a /reload (read once here: rune.session is a call into Go)
local NAME_KEY = "player_name"
local kept_name = rune.session.get(NAME_KEY)
local function name() return game.name or kept_name end
P.name = name

-- name -> file -> its table: two lookups a call once read (the path is
-- built only the first time)
local mine = {}
function P.mine(file)
  local n = name()
  if not n then return {} end
  local by = mine[n]
  if not by then by = {}; mine[n] = by end
  local t = by[file]
  if not t then
    t = P.data("characters/" .. n .. "/" .. file, "characters/yourname/" .. file)
    by[file] = t
  end
  return t
end
function P.mine_broken(file)
  local n = name()
  if not n then return nil end
  P.mine(file)
  return broken["characters/" .. n .. "/" .. file]
end
function P.mine_path(file)
  local n = name()
  return n and path("characters/" .. n .. "/" .. file) or nil
end

-- Your character's file (characters/<name>/character.lua), nil before login
local function section()
  return name() and P.mine("character") or nil
end

function P.get(key, who)
  local s = section()
  local v = s and s[key]
  if v == nil and who then
    local n, err = name(), P.mine_broken("character")
    if err then util.err(who .. " no " .. key .. ": " .. err); return nil end
    util.warn(who .. " no " .. key .. (n and (" in private/playerdata/characters/" .. n .. "/character.lua.")
      or " - not logged in yet."))
  end
  return v
end

-- subclass (as GMCP spells it) -> level -> the combined table: two lookups
-- a call once built; the lowercase name and the merge only the first time
local built = {}
local function build(c, lvl)
  local t = P.data("classes")[c:lower()]
  if type(t) ~= "table" then return false end   -- false: none, kept too
  local levels = {}
  for k in pairs(t) do if type(k) == "number" then levels[#levels + 1] = k end end
  if not levels[1] then return t end   -- no brackets: as written
  table.sort(levels)
  local out = {}
  for k, v in pairs(t) do if type(k) ~= "number" then out[k] = v end end
  for _, l in ipairs(levels) do
    if l > lvl then break end
    if type(t[l]) == "table" then for k, v in pairs(t[l]) do out[k] = v end end
  end
  return out
end
function P.class(subclass)
  local c = subclass or game.subclass
  if not c then return nil end
  local lvl = game.level or math.huge
  local by = built[c]
  if not by then by = {}; built[c] = by end
  local out = by[lvl]
  if out == nil then out = build(c, lvl); by[lvl] = out end
  return out or nil
end

-- {heal.item}: a field of a table, as deep as the dots go
local function lookup(s, key)
  local v = s
  for part in key:gmatch("[^.]+") do
    if type(v) ~= "table" then return nil end
    v = v[part]
  end
  return v
end

function P.fill(text)
  if not text:find("{", 1, true) then return text end
  local s, gone = section() or {}, nil
  local out = text:gsub("{([%w_][%w_.]*)}", function(key)
    local v = lookup(s, key)
    if type(v) ~= "string" then gone = gone or key; return "" end
    return v
  end)
  if gone then P.get(gone, "[player] {" .. gone .. "}:"); return nil, gone end
  return out
end

-- The name kept for a /reload; the character's file read now, so a
-- missing one is said (P.data) at login, not at first use
rune.gmcp.on("char.base", function()
  if game.name and game.name ~= kept_name then kept_name = game.name; rune.session.set(NAME_KEY, game.name) end
  section()
end, { name = "player_name" })

require("client.alias").filler(P.fill)   -- {key} in /alias

-- home = { cmd = "home" or "recall", vnum = the room it lands in }: required.
-- Checked at each login and /reload; missing or incomplete, loudly - a red
-- line and a crit alert (red, a beep, a notification). Its readers (travel,
-- moons, bcc, a manor script) don't check: without it they fail
local function check_home()
  local h = P.get("home")
  if type(h) == "table" and type(h.cmd) == "string" and h.cmd ~= "" and type(h.vnum) == "number" then return end
  local err = P.mine_broken("character")
  local msg = err and ("[player] no home: " .. err) or "[player] no home = { cmd = \"home\" or \"recall\", vnum = <the room it lands in> } in private/playerdata/characters/"
    .. (name() or "<name>") .. "/character.lua - g, qc and routes fail until it's set; /reload after."
  local function say()
    util.err(msg)
    local alerts = package.loaded["client.alerts"]
    if type(alerts) == "table" then alerts.alert("crit", 60, "HOME", "home isn't set in character.lua - see the main pane")
    else util.notify("HOME: home isn't set in character.lua") end
  end
  if showing then say() else rune.timer.after(SHOW_AFTER, say) end
end
game.on_login(check_home)

return P
