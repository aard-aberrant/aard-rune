-- Logging in: answers the game's two login prompts from
-- private/moduledata/login/credentials.txt - make it from
-- private-examples/moduledata/login/credentials.txt, and keep it chmod 600.
-- One line per character, its name as the game spells it, lowercased:
--   yourname = yourpassword
--   youralt  = "  a password with spaces  "
--   another  =                 (nothing: the name sent, you type the password)
-- Spaces around a value are dropped, and so is a " # comment" after it. A
-- value in matching quotes ("..." or '...') is kept exactly as written
-- inside them - quote a password that has spaces at its ends or " #" in
-- it. # starts a comment line.
-- Which character: character = "<name>" in private/playerdata/modules.lua;
-- not set, the file's only one. No file: the prompts are left for you.
-- Several and none set: the same, and a warning. That character not in
-- the file: its name is sent, you type the password (a warning). Another
-- character: change it, then /reload. The warnings come 3 s after load:
-- the main pane is cleared while loading.
-- The passwords stay in this file's locals: nothing exported, nothing in
-- player data, so no {key} or other module reaches them.
-- Game text (there is no GMCP before you're in), the prompts as seen live:
--   What be thy name, adventurer?
--   Existing profile loaded - please enter your password.
-- Each is answered once per connection. Rune hands a line to a trigger as
-- output or as a prompt (a partial line, on: "prompt"), and which these are
-- isn't known, so both are watched - only until you're in the game.
-- send_raw: no alias or ; expansion.
-- Once in the game: your login settings and commands - below.

local util = require("client.util")      -- moduledata (credentials.txt)
local game = require("modules.core.game")   -- on_login: in the game
local player = require("modules.core.player")   -- modules.lua's character; your login settings

local cred
do
  local all, count, only = {}, 0, nil
  local f = io.open(util.moduledata("login") .. "/credentials.txt", "r")
  if f then
    for raw in f:lines() do
      local line = raw:gsub("\r$", "")
      local key, value = line:match("^%s*([%w_]+)%s*=(.*)$")
      if key and not line:match("^%s*#") then
        value = value:match("^%s*(.-)%s*$")
        local q = value:sub(1, 1)
        local close = (q == '"' or q == "'") and value:find(q, 2, true)
        if close then
          value = value:sub(2, close - 1)          -- quoted: as written
        else
          value = value:gsub("%s+#.*$", "")        -- unquoted: no comment
        end
        key = key:lower()
        if all[key] == nil then count = count + 1; only = key end
        all[key] = value
      end
    end
    f:close()
  end
  local who = player.data("modules").character
  who = type(who) == "string" and who:lower() or nil
  if not who and count == 1 then who = only end
  local problem
  if not f then
    who = nil
  elseif not who then
    if count > 1 then problem = "[login] credentials.txt has " .. count .. " characters - set character = \"<name>\" in private/playerdata/modules.lua." end
  elseif all[who] == nil then
    problem = "[login] no " .. who .. " in credentials.txt - the name is sent, type the password."
  end
  if who then cred = { name = who, password = all[who] ~= "" and all[who] or nil } end
  if problem then rune.timer.after(3, function() util.warn(problem) end) end
end

if cred and cred.name then
  local name_sent, pw_sent = false, false
  local trigs = {}

  -- The four prompt triggers exist only from connecting to being in the
  -- game: added at load and on each connect, removed at login
  local function disarm()
    for _, t in ipairs(trigs) do t:remove() end
    trigs = {}
  end
  local function name()
    if name_sent then return end
    name_sent = true
    rune.send_raw(cred.name)
  end
  local function password()
    if pw_sent or not cred.password then return end
    pw_sent = true
    rune.send_raw(cred.password)
  end
  local function arm()
    disarm()
    name_sent, pw_sent = false, false
    for _, on in ipairs({ "output", "prompt" }) do
      trigs[#trigs + 1] = rune.trigger.contains("What be thy name, adventurer?", name, { name = "login_name_" .. on, on = on })
      trigs[#trigs + 1] = rune.trigger.contains("please enter your password", password, { name = "login_pw_" .. on, on = on })
    end
  end
  arm()
  rune.hooks.on("connecting", arm, { name = "login_reset" })
  game.on_login(disarm)   -- in the game, so the watch goes
end

-- At each login, from your character's login section (modules/core/player):
--   login = {
--     config = { noweather = "on" },   -- game settings: "config <key> <value>"
--     send   = { "heighten" },         -- commands
--   }
-- config: by GMCP at every login, a /reload's too (cheap, and a setting
-- changed meanwhile is put back); the reply, "## Setting <key> to
-- <value>." (its shape seen for noweather), hidden by a trigger that lives
-- until it comes (or 10 s). A module can ask for a setting of its own -
-- login.config(key, value): it wins over yours (moons: noweather off), and
-- is sent at once if you're in the game already.
-- send: at a real login only - Rune started, or a reconnect - not after a
-- /reload; not while fighting (state 8). Sent before the minimap's login
-- "map" (this module loads first), so a heighten is up before that map is
-- drawn. game.on_login fires after a /reload too; rune.session (kept across
-- a /reload, not a restart) tells them apart: "1" from login to disconnect.
local login = {}
local wanted = {}        -- key -> value modules asked for (login.config)
local in_game = false    -- this login's settings sent

local function setting(key, value)
  local reply = "## Setting " .. key .. " to " .. value .. "."
  util.await("exact", reply, function(_, ctx) return util.hide(ctx) end, "login_cfg_" .. key .. "_" .. value)
  rune.gmcp.send("config " .. key .. " " .. value)
end

function login.config(key, value)
  key, value = tostring(key), tostring(value)
  wanted[key] = value
  if in_game then setting(key, value) end
end

local function mine()
  local t = player.get("login")
  return type(t) == "table" and t or {}
end

local IN_GAME = "login_in_game"
local reloaded = rune.session.get(IN_GAME) == "1"   -- in the game before this /reload
game.on_login(function()
  local skip = reloaded
  reloaded = false
  rune.session.set(IN_GAME, "1")
  in_game = true
  local cfg = {}
  for k, v in pairs(type(mine().config) == "table" and mine().config or {}) do cfg[tostring(k)] = tostring(v) end
  for k, v in pairs(wanted) do cfg[k] = v end
  for k, v in pairs(cfg) do setting(k, v) end
  if skip or game.state == 8 then return end
  local send = mine().send
  if type(send) == "table" and send[1] then rune.send_raw(table.concat(send, "\n")) end
end)
rune.hooks.on("disconnected", function()
  in_game = false
  rune.session.set(IN_GAME, "0")
end, { name = "login_left_game" })

return login
