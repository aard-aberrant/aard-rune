-- #N with groups and a round number (require("client.alias.repeat")).
-- Rune's own #N repeats one command only - it splits at ; first. Here:
--   #4 kill orc; get all          Rune's own: kill orc 4 times, then get all
--   #4 {kill orc; get all}        the group, 4 times
--   #4 kill #.orc; get all        kill 1.orc ... kill 4.orc, then get all
--   #4 {kill #.orc; get all}      kill 1.orc, get all, kill 2.orc, get all ...
-- # after the #N is the round, 1 to N - every one ("gt we're #1" too).
-- Without braces the command before the first ; is repeated and the rest
-- sent once, as Rune does; a line with neither braces nor # is left to
-- Rune. Run here, not as a rewrite: Rune would
-- echo and keep in history the whole expanded line. Echoed and kept as
-- typed instead (rune.input.echo: Rune's own echo of a typed line,
-- log-echo included); after history_typed (client/history/init.lua,
-- priority 50), so history.log has it as typed too. The commands go
-- through Rune (rune.send): split at ;, aliases expanded.
-- Not at a hidden (password) prompt: the line goes to the game as typed
local util = require("client.util")

local MAX_REPEAT = 100
rune.hooks.on("input", function(text, ctx)
  if ctx.mode ~= "command" or ctx.hidden then return end
  local n, body = text:match("^%s*#(%d+)%s*(.-)%s*$")
  if not n then return end
  local group = body:match("^{(.*)}$")
  if not group and not body:find("#", 1, true) then return end   -- Rune's own
  n = tonumber(n)
  if n < 1 or n > MAX_REPEAT then
    util.warn("[alias] #N: N from 1 to " .. MAX_REPEAT .. ".")
    return false
  end
  local sep = rune.config.get("command_separator")
  local rep, rest = group, nil
  if not group then   -- the first command repeated, the rest once
    local at = body:find(sep, 1, true)
    rep, rest = at and body:sub(1, at - 1) or body, at and body:sub(at + #sep) or nil
  end
  rune.input.echo(text)
  rune.history.add(text)
  local out = {}
  for i = 1, n do out[i] = (rep:gsub("#", tostring(i))) end
  if rest and rest:match("%S") then out[#out + 1] = rest end
  rune.send(table.concat(out, sep))
  return false
end, { name = "alias_repeat_group", priority = 60 })

return true
