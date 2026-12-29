-- Aardwolf for Rune. See README.md and ARCHITECTURE.md.

-- The files, by folder. Lua's require
-- runs each once, and /reload starts a fresh Lua state. A file returns its
-- table when others use it; requires never go in a circle:
--   client/       the client, game-agnostic: util, debug, help, profile, and
--              the tools (alerts, log, act, alias, copy, alarm, infomsg,
--              history) - always loaded, slash commands; nothing here
--              requires a module
--   client/ui/        colors, theme, view (the data), screen (the display engine),
--              templates/ (the widget templates), widget (a widget as a
--              value), process and format (the
--              generic processors and formatters) - framework
--   display/  the screen (screen.lua: the containers' rectangles) and
--              what each container shows (status, group, comms, info,
--              affects, minimap): widgets on the modules' data
--   modules/<name>/  everything that does something in the game or knows
--              Aardwolf, a folder each: init.lua (the module), and its
--              process.lua / format.lua (what its data becomes on screen)
--              when it shows something. A module requires the libraries
--              and the modules it uses
--   modules/core/  game, player, tags, areas, invmon, inventory - always loaded (below)
--   areas/<zone>/  an area: <zone>.lua while you're in it (loaded by
--              core/areas), init.lua - a module - for what works anywhere
-- The rest load from your list, private/playerdata/modules.lua (below).
-- display/ is the default screen (layout and theme; private/display/
-- replaces a file), migrate/ a TinTin++ map converter. This file only
-- sets Rune up and loads the features.
-- A module is a folder: require("modules.eq") is modules/eq/init.lua.
-- private/ first: a file at the same path under private/ (yours,
-- git-ignored) replaces the shared one, and one only there is added - for
-- every require from here on. Rune adds this folder to package.path only
-- while init.lua runs, so this lasts just as long: PATH keeps it for the
-- modules loaded at login (below). Zone scripts, loaded later, are found by
-- modules/core/areas/init.lua, which looks in private/ too
do
  local cfg = rune.config_dir
  package.path = cfg .. "/private/?.lua;" .. cfg .. "/private/?/init.lua;"
    .. cfg .. "/?/init.lua;" .. package.path
end
local PATH = package.path
local util = require("client.util")

-- Each feature on its own: include(m) is require(m)
-- with its error caught - the rest still load (a plain require's error
-- would stop this file there, and nothing after it would load). Rune's own
-- red [Script Error] line comes while loading, and the main pane clears at
-- startup, so it isn't seen: the failures are reported REPORT_AFTER s later - a red line
-- each, a LOAD crit alert (its notification too), and a line each in
-- load-errors.log (util.state_dir). Also the subclass's modules (below).
-- Cost: a pcall per module at load; the timer only after a failure.
local REPORT_AFTER = 3
local failed, report_due = {}, false
local function report()
  report_due = false
  local list = failed
  failed = {}
  local names = {}
  for _, f in ipairs(list) do
    names[#names + 1] = f.m
    util.err("[init] " .. f.m .. " didn't load: " .. f.err)
    util.append_log("load-errors.log", os.date("%Y-%m-%d %H:%M:%S") .. "\t" .. f.m .. "\t" .. f.err, "[init]")
  end
  local text = table.concat(names, ", ") .. " didn't load - see the main pane"
  local alerts = package.loaded["client.alerts"]
  if type(alerts) == "table" then alerts.alert("crit", 30, "LOAD", text) else util.notify("LOAD: " .. text) end
end
local function load_failed(m, err)
  failed[#failed + 1] = { m = m, err = tostring(err) }
  if not report_due then
    report_due = true
    rune.timer.after(REPORT_AFTER, report)
  end
end
local function include(m)
  local ok, err = pcall(require, m)
  if ok then return err end
  load_failed(m, err)
end

-- The Rune this config needs, by version (see
-- util.rune_at_least): what client/util.lua and the modules use - 0 s timers,
-- the quarantined hook, rune.profile and its snapshots, rune.state_dir,
-- rune.input.echo: v0.15.0. A module
-- needing something newer checks for itself (util.need_rune at its top:
-- only it fails to load). Too old: reported as a failure above (red line,
-- LOAD alert); the config loads on
local RUNE_MIN = "v0.15.0"
if not util.rune_at_least(RUNE_MIN) then
  load_failed("Rune " .. tostring(rune.version), "build too old - needs " .. RUNE_MIN
    .. " or newer (rune.input.echo, rune.state_dir, profile snapshots); update Rune")
end
-- /profile startup (client/profile.lua, which wraps Rune's /profile). After
-- /profile startup run, it times every require from here to startup_end()
-- below; otherwise both do nothing
local profile = require("client.profile")

-- Rune's own "[System] Reloading scripts..." / "Scripts reloaded" lines:
-- off, as "[init] loaded." below says the same.
-- Named core hooks, disabled again at every load
rune.hooks.disable("notice-reloading")
rune.hooks.disable("notice-reloaded")
profile.startup_begin()
include("display.screen")  -- the containers

-- Ctrl+E goes to the end of the input line, as in a shell (Ctrl+A already
-- goes to the start). Rune binds Ctrl+E to "edit the line in $EDITOR" -
-- that moves to Alt+E. set_cursor takes a byte offset, and #text is the
-- line's length in bytes
rune.bind("ctrl+e", function()
  rune.input.set_cursor(#rune.input.get())
end)
rune.bind("alt+e", "input.open_editor")

-- Mouse wheel scrolling (3 lines a tick, the pane under the pointer).
-- While Rune has
-- the mouse, a drag goes to Rune, not to tmux or the terminal, so text can't
-- be selected. F12 switches it: on to scroll with the wheel, off to select
-- and copy. Starts on. Off, a drag is tmux's (mouse on in tmux.conf) and
-- takes whole screen rows; R during the drag makes it a rectangle - one
-- pane (confirmed live), copied to the clipboard on release
local mouse_on = true
rune.config.set("mouse", mouse_on)
rune.bind("f12", function()
  mouse_on = not mouse_on
  rune.config.set("mouse", mouse_on)
  if mouse_on then
    util.say("[mouse] wheel scrolling on - F12 to select text")
  else
    util.say("[mouse] off - drag to select (R while dragging: one pane only), F12 for wheel scrolling")
  end
end)

-- Sending a command while the main pane is scrolled back jumps it to live
-- output: the pane's own scroll_to_bottom. The status line shows SCROLLED
-- meanwhile (display/status.lua). A pane can't take a background
-- color - Rune's layout refuses bg/background/style (tried)
rune.hooks.on("input", function()
  if rune.state.scroll_mode ~= "scrolled" then return end
  pcall(rune.pane.scroll_to_bottom, "output")
end, { name = "jump_on_input" })

-- The framework
include("client.help")             -- /help: every command, registered by its module
include("client.debug")            -- debug [topic] [on|off]: the modules' debug output
include("client.ui.view")              -- the display engine: modules publish data, widgets show it

-- Your modules: private/playerdata/modules.lua (private-examples/playerdata/
-- has one listing every shared module):
--   return {
--     history = 10000,                                         -- lines kept (0: off)
--     modules = { "eq", "spellup", "areas.blackclaw", ... },   -- every character
--   }
-- plus, loaded at login: modules = { ... } in your character's file
-- (playerdata/characters/<name>/character.lua) and in your subclass's section of
-- playerdata/classes.lua (shaman = { modules = { "moons" } })
-- A name is a folder under modules/ ("eq" is modules/eq/init.lua; a
-- private one under private/modules/). Loaded in the order listed; a module
-- loads what it requires itself, listed or not. No file, or a broken one: core
-- only, and a LOAD alert saying so. Read here, before the client tools: history's size
-- is in it; the lists load below, after the layout.
local MODS = util.private .. "/playerdata/modules.lua"
local mods
do
  local err, missing
  mods, err, missing = util.read_data(MODS)
  if not mods then
    load_failed("private/playerdata/modules.lua", missing
      and "missing - only the core modules loaded; private-examples/playerdata/modules.lua is a start"
      or err .. " - only the core modules loaded; fix it, then /reload")
  end
  mods = mods or {}
end
-- The client's tools: always loaded, whatever the game - slash commands
include("client.alerts")   -- crit / warn alerts: the info pane flashes them, a desktop notification each
include("client.log")      -- /log: files in userlogs/, REC on the status bar
include("client.act")      -- /act, /unact: your own triggers (private/clientdata/act/acts.txt)
include("client.alias")    -- /alias, /unalias: your own aliases (private/clientdata/alias/aliases.txt, loaded below); { } and #N
include("client.copy")     -- /copy
include("client.alarm")    -- /alarm
include("client.infomsg")  -- /infomsg: your own text on the info pane
do   -- history: modules.lua's history lines kept (default 10,000; 0: off)
  local history = include("client.history")
  if history then history.size(mods.history == nil and 10000 or mods.history) end
end

-- Core: always loaded - what nearly everything builds on
include("modules.core.game")    -- GMCP state: you, the room, the fight
include("modules.core.game.clock")  -- the game's hour (time, each tick), for TCK
include("modules.core.player")  -- your player data (private/playerdata/)
include("modules.core.tags")    -- the game's tag lines, hidden or cut out
include("modules.core.where")   -- where, asked out of sight: is a mob here, in which room
include("modules.core.areas")   -- the areas, and each one's script while you're in it
include("modules.core.invmon")  -- what you wear, from the invmon tag and a hidden eqdata
include("modules.core.inventory")  -- counting a container's items (a hidden invdata)
local game = require("modules.core.game")
local player = require("modules.core.player")

-- The layout: what each container shows. A widget whose data no module
-- provides yet waits, drawing nothing and taking no room - a module not
-- in your list, or one that loads at login (below)
include("display.status")  -- the status bars (TCK, HP/MN/MV, the focus spot ...) - before the
                                -- list pane: its first bar runs the engine's pass (no extra bar)
include("display.list")     -- the list pane: your campaign, else your group
include("display.comms")    -- the comms pane: channels, tells, remote socials
include("display.info")     -- the info pane: bcc, alerts, infomsg, quest, campaign, charinfo; /pane info
include("display.affects")  -- the affects pane, saf, affectsreset
include("display.minimap")  -- the minimap pane

local function load_list(list, who)
  for _, m in ipairs(type(list) == "table" and list or {}) do
    m = tostring(m)
    local name = m:match("^areas%.") and m or ("modules." .. m)
    local ok, err = pcall(require, name)
    if not ok then load_failed(name .. (who and (" (" .. who .. ")") or ""), err) end
  end
end
load_list(mods.modules)
-- Your /alias aliases, after the modules' own: a clash keeps the config's
do
  local alias = package.loaded["client.alias"]
  if type(alias) == "table" then alias.load() end
end

-- Per-character modules: modules = { ... } in your character's file, then
-- in your subclass's section of classes.lua (modules/core/player). The
-- character and subclass come in GMCP char.base:
--   at the first login after Rune starts, they load then. From
--     game.on_login, so the login actions they add still run for this
--     login (game.lua's loop runs ones added while it runs). Rune has
--     dropped this folder from package.path by then: PATH has it back for
--     the requires
--   a /reload loads them at once: who it was is kept in rune.session
--   another character or subclass later (a remort, a relog): a /reload
--     (rune.reload) - Lua can't take a module's triggers and slots back out
local KEY = "init_char_modules"
local loaded_for = rune.session.get(KEY)
local function load_char(key)
  local n, sub = key:match("^(.-)/(.*)$")
  local mine = player.mine("character")
  local class = player.class(sub) or {}
  local was = package.path
  package.path = PATH
  load_list(mine.modules, n)
  load_list(class.modules, sub)
  package.path = was
end
if loaded_for then load_char(loaded_for) end
local function char_check()
  local n, sub = player.name(), game.subclass
  if not (n and sub) then return end
  local key = n .. "/" .. sub
  if key == loaded_for then return end
  rune.session.set(KEY, key)
  local was = loaded_for
  loaded_for = key   -- once: more char.base before the reload ask for none
  if was then
    util.say("[init] now " .. n .. " the " .. sub .. " - reloading for its modules.")
    rune.reload()   -- Rune applies it after this handler
  else
    load_char(key)
  end
end
game.on_login(char_check)
rune.gmcp.on("char.base", char_check, { name = "init_char_modules" })

profile.startup_end()   -- the requires above, timed after /profile startup run

util.say("[init] loaded.")
