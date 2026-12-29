-- grep (require("modules.grep")): only the lines of a command's output that
-- match.
--   grep [-v] <pattern> <command>      grep deed score
--   grep [-v] <pattern> {cmd; cmd}     several commands
--                                      (client/alias/braces.lua)
-- The pattern is one word or a "quoted phrase", plain text, any case.
-- -v: the lines that don't match. The command goes through your aliases.
-- The output is found between two game echoes, {grep} and {/grep} (the
-- game's echo command; the WCC plugin relies on it - not checked here).
-- The filter is an output hook after Rune's triggers (priority 100), so it
-- sees only lines left to show: the minimap, tags and every trigger get
-- the whole output as usual.
-- Anything else arriving meanwhile (a tell, a room message) is filtered
-- too, and blank lines are dropped. Output a script prints locally isn't
-- the game's and passes through unfiltered. No end marker within LIMIT
-- seconds: filtering stops with a warning.
-- Cost: none between greps - an exact alias, and the output hook exists
-- only while one runs: a lower and a plain find per line.
local util = require("client.util")
local braces = require("client.alias.braces")

local warn, trim = util.warn, util.trim

local START, STOP = "{grep}", "{/grep}"
local LIMIT = 10
local USAGE = "grep [-v] <pattern> <command | {cmd; cmd}>"

local hook            -- the output hook while a grep runs
local on = false      -- between the markers
local pat, invert
local watch = util.slot()

local function finish()
  watch.stop()
  if hook then hook:remove(); hook = nil end
  on = false
end

local function filter(line)
  local c = line:clean()
  if not on then
    if c == START then on = true; return false end
    return   -- arrived before the command's output
  end
  if c == STOP then finish(); return false end
  if not c:find("%S") then return false end
  if (c:lower():find(pat, 1, true) ~= nil) == invert then return false end
end

-- invert, pattern (lowercased), commands (for rune.send); nil if it doesn't parse
local function parse(args)
  local s = trim(args)
  local inv = false
  local rest = s:match("^%-v%s+(.*)$")
  if rest then inv, s = true, rest end
  local p, cmds
  if s:sub(1, 1) == '"' then
    p, cmds = s:match('^"([^"]+)"%s+(.+)$')
  else
    p, cmds = s:match("^(%S+)%s+(.+)$")
  end
  if not p then return nil end
  cmds = braces.arg(cmds)
  if not cmds then return nil end
  return inv, p:lower(), cmds
end

rune.alias.exact("grep", function(args)
  if hook then warn("[grep] one is already running."); return end
  local inv, p, cmds = parse(args)
  if not p then warn("[grep] " .. USAGE); return end
  invert, pat, on = inv, p, false
  -- 150: above Rune's triggers (100), so a line hidden here has already
  -- reached them (below 100 it wouldn't: a hidden <MAPSTART> and the
  -- minimap misses its block, hidden tag lines go unread); below /copy's
  -- copy_keep (200, client/copy), so what /copy keeps is what was shown
  hook = rune.hooks.on("output", filter, { name = "grep_filter", priority = 150 })
  watch.start(LIMIT, function()
    finish()
    warn("[grep] no end marker in " .. LIMIT .. " s, stopped.")
  end)
  rune.send_raw("echo " .. START)
  rune.send(cmds)
  rune.send_raw("echo " .. STOP)
end)

-- Help (client/help.lua): /help
require("client.help").add("grep", USAGE,
  "only the output lines that contain the pattern (-v: that don't). Pattern: one word or a \"quoted phrase\", any case. Several commands: in braces, ; between them")

return true
