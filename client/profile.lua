-- Profiling, on Rune's own profiler.
-- Rune's /profile does the timing and the snapshots: on, off, report,
-- reset, save, load, list, compare, delete (/help profile). Snapshots are
-- files in Rune's state directory (<state_dir>/profiles): they outlast
-- quitting Rune.
-- This file adds one thing Rune's profiler can't see, script loading, as
-- a subcommand of Rune's /profile (wrapped, as client/help.lua wraps /help:
-- everything else goes to Rune's handler unchanged):
--   /profile startup run   /reload, timing each require in init.lua (the
--                          map load too)
--   /profile startup       the last result: each require's own ms (the
--                          requires it made taken off), slowest first
-- Cost: nothing per line - the wrapper runs only when /profile is typed;
-- the timing only during the one /reload asked for.
local util = require("client.util")

local M = {}
local say, warn = util.say, util.warn
local START_KEY = "profile_startup"   -- rune.session
local startup = nil   -- { { name, secs } ... } after /profile startup run

-- Startup timing --------------------------------------------------------------
-- init.lua calls M.startup_begin() before its requires and M.startup_end()
-- after them; both do nothing unless /profile startup run set the flag.
-- Clock: rune.time (wall clock, 0.24 µs steps)

local clock = rune.time
local real_require, t_all
function M.startup_begin()
  if rune.session.get(START_KEY) ~= "1" then return end
  rune.session.delete(START_KEY)
  startup, real_require = {}, require
  t_all = clock()
  local d, kids = 0, {}
  require = function(name)   -- the global, put back in startup_end
    if package.loaded[name] then return real_require(name) end
    d = d + 1
    kids[d] = 0
    local t0 = clock()
    local r = real_require(name)
    local dt = clock() - t0
    startup[#startup + 1] = { name, dt - kids[d] }
    d = d - 1
    if d > 0 then kids[d] = kids[d] + dt end
    return r
  end
end

function M.startup_end()
  if not real_require then return end
  require = real_require
  real_require = nil
  table.sort(startup, function(a, b) return a[2] > b[2] end)
  table.insert(startup, 1, { "(all of init.lua's requires)", clock() - t_all })
end

local function show_startup()
  if not startup then
    say("[profile] no startup timing since the last /reload - /profile startup run.")
    return
  end
  say("[profile] startup: each require, ms")
  for _, s in ipairs(startup) do rune.echo(string.format("  %-40s %9.1f", s[1], s[2] * 1000)) end
end

-- /profile, wrapped -----------------------------------------------------------
-- Rune's handler and description, taken before ours replaces them (Rune's
-- documented way to extend a built-in command: reference/api/command.md)

local core = rune.command.get("profile")
local core_profile = core and core:action()
local core_desc = "Profile Lua callback execution"
for _, c in ipairs(rune.command.list()) do
  if c.name == "profile" and c.description ~= "" then core_desc = c.description end
end

rune.command.add("profile", function(args)
  local sub, rest = util.trim(args or ""):match("^(%S*)%s*(.-)$")
  if sub:lower() == "startup" then
    rest = rest:lower()
    if rest == "" then
      show_startup()
    elseif rest == "run" then
      rune.session.set(START_KEY, "1")
      say("[profile] reloading to time init.lua's requires - /profile startup shows them.")
      rune.reload()   -- Rune applies it after this command
    else
      warn("[profile] startup [run] - run: time the next /reload's requires; bare: the last result.")
    end
    return
  end
  if core_profile then return core_profile(args) end
  warn("[profile] Rune's /profile isn't there to pass \"" .. tostring(args) .. "\" to.")
end, core_desc .. "; startup [run]: time init.lua's requires")

return M
