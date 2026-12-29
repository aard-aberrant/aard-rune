-- { } and #N (require("client.alias.braces")): a ; inside braces
-- stays inside, only one outside them splits the line. Rune's own
-- splitter knows no braces, and its #N repeats one command only.
--   look; #4 {kill #.orc; get all}; sac all
--   #4 {#3 say hi}                12 times
--   #4 kill #.orc; get all        kill 1.orc ... kill 4.orc, then get all
--   autoassist off; defer {c armor; c bless}    one argument, for the alias
-- # is the round, 1 to N, of the nearest #N ("gt we're #" too): an inner
-- #N keeps its own. A } missing, or anything between a } and the
-- next ; : nothing is sent.
-- Where it holds: lines you type (the hook below), /alias and /act
-- commands, and the argument of an alias that takes braces (defer, grep,
-- map exit, map link, map plan edit). Not a rune.send in a script.
--   braces.line(text)   the text for Rune to split: #N done, a ; inside
--                      { } doubled (Rune's literal ;). text itself when it has
--                      nothing for us; nil, why when it can't be sent
--   braces.arg(text)    an alias's argument, "{a; b}" or one command, the
--                      same way, for rune.send
--   braces.list(text)   the same as a list, one command each
--   braces.inner(text)  "{a; b}" -> "a; b", no braces -> as it is; nil, why
-- Typed lines are run here, not rewritten: Rune would echo and keep in
-- history the whole expanded line. Echoed and kept as typed instead
-- (rune.input.echo: Rune's own echo of a typed line, log-echo included);
-- after history_typed (client/history/init.lua, priority 50), so
-- history.log has it as typed too.
-- Not at a hidden (password) prompt: the line goes to the game as typed.
-- Cost: two finds per typed line; nothing per game line.
local util = require("client.util")
local trim = util.trim

local braces = {}

local MAX_REPEAT = 100      -- one #N with a { } or a round
local MAX_COMMANDS = 1000   -- a whole line: Rune stops there, half way through

local function separator() return rune.config.get("command_separator") end

-- text's commands, split at each sep outside braces. braced: text is
-- the inside of a { }; if not, a doubled sep is Rune's literal one. Second:
-- true if a sep was inside braces. nil, why: a { left open
local function split(text, sep, braced)
  local out, scoped = {}, false
  local depth, cur, from, i = 0, "", 1, 1
  while i <= #text do
    local c = text:sub(i, i)
    if c == "{" then depth = depth + 1
    elseif c == "}" then depth = math.max(0, depth - 1)
    elseif text:sub(i, i + #sep - 1) == sep then
      local after = i + #sep
      if depth > 0 then scoped = true
      elseif not braced and text:sub(after, after + #sep - 1) == sep then
        cur, from = cur .. text:sub(from, after - 1), after + #sep
        i = from - 1
      else
        out[#out + 1] = cur .. text:sub(from, i - 1)
        cur, from = "", after
        i = from - 1
      end
    end
    i = i + 1
  end
  out[#out + 1] = cur .. text:sub(from)
  if depth > 0 and (scoped or #out > 1) then return nil, "no closing }" end
  return out, scoped
end

-- "#4 ..." -> 4, "..."
local function repeated(cmd)
  local n, body = cmd:match("^#(%d+)%s*({.*)$")
  if not n then n, body = cmd:match("^#(%d+)%s+(%S.*)$") end
  return tonumber(n), body
end

function braces.inner(text)
  text = trim(text)
  if text:sub(1, 1) ~= "{" then return text end
  local after = text:match("^%b{}()")
  if not after then return nil, "no closing }" end
  if after <= #text then return nil, "a ; is missing after the }" end
  return text:sub(2, -2)
end

-- text with # as the round, but not in a #N command inside it
local function with_round(text, round, sep, braced)
  if not text:find("#", 1, true) then return text end
  local out, depth, i, start = {}, 0, 1, true
  while i <= #text do
    local c = text:sub(i, i)
    if start and repeated(text:match("^%s*(.*)$", i)) then
      -- the inner #N's whole command: to the next sep or } at its depth
      local j, d = i, 0
      while j <= #text do
        local e = text:sub(j, j)
        if e == "{" then d = d + 1
        elseif e == "}" then
          if d == 0 then break end
          d = d - 1
        elseif d == 0 and (braced or depth > 0) and text:sub(j, j + #sep - 1) == sep then break end
        j = j + 1
      end
      out[#out + 1] = text:sub(i, j - 1)
      i, start = j, false
    else
      if c == "{" then depth, start = depth + 1, true
      elseif c == "}" then depth, start = math.max(0, depth - 1), false
      elseif (braced or depth > 0) and text:sub(i, i + #sep - 1) == sep then
        start = true
        out[#out + 1] = sep:sub(1, -2)
        i = i + #sep - 1
        c = text:sub(i, i)
      elseif c:find("%S") then start = false end
      out[#out + 1] = c == "#" and round or c
      i = i + 1
    end
  end
  return table.concat(out)
end

-- One command into out, its #N done. Why not, or nil
local function run(cmd, sep, out)
  cmd = trim(cmd)
  if cmd == "" then return nil end
  local n, body = repeated(cmd)
  if not n then
    out[#out + 1] = cmd
    return #out > MAX_COMMANDS and "over " .. MAX_COMMANDS .. " commands" or nil
  end
  local braced = body:sub(1, 1) == "{"
  if n < 1 or n > MAX_REPEAT and (braced or body:find("#", 1, true)) then
    return "#N: N from 1 to " .. MAX_REPEAT
  end
  if braced then
    local err
    body, err = braces.inner(body)
    if not body then return err end
  end
  for round = 1, n do
    local text = with_round(body, tostring(round), sep, braced)
    local before = #out
    for _, c in ipairs(braced and split(text, sep, true) or { text }) do
      local err = run(c, sep, out)
      if err then return err end
    end
    if #out == before then return "nothing in the { }" end
  end
end

-- The commands as Rune splits them back: "; " between (the space keeps one
-- that starts with a ; apart), a ; in one doubled
local function encode(cmds, sep)
  local pat, twice = sep:gsub("%W", "%%%0"), (sep .. sep):gsub("%%", "%%%%")
  local out = {}
  for i, c in ipairs(cmds) do out[i] = c:gsub(pat, twice) end
  return table.concat(out, sep .. " ")
end

local function expand(cmds, sep, list)
  local out = {}
  for _, c in ipairs(cmds) do
    local err = run(c, sep, out)
    if err then return nil, err end
  end
  if not out[1] then return nil, "nothing in the { }" end
  if not list then return encode(out, sep) end
  for i, c in ipairs(out) do out[i] = encode({ c }, sep) end
  return out
end

function braces.line(text)
  if not text:find("{", 1, true) and not text:find("#%d") then return text end
  local sep = separator()
  local cmds, ours = split(text, sep)
  if not cmds then return nil, ours end
  for _, c in ipairs(cmds) do
    local n, body = repeated(trim(c))
    -- a plain #N is Rune's own
    if n and body:find("[{#]") then ours = true end
  end
  if not ours then return text end
  return expand(cmds, sep)
end

local function arg(text, list)
  local body, err = braces.inner(text)
  if not body then return nil, err end
  local sep = separator()
  if trim(text):sub(1, 1) ~= "{" then return expand({ body }, sep, list) end
  local cmds
  cmds, err = split(body, sep, true)
  if not cmds then return nil, err end
  return expand(cmds, sep, list)
end
function braces.arg(text) return arg(text) end
function braces.list(text) return arg(text, true) end

rune.hooks.on("input", function(text, ctx)
  if ctx.mode ~= "command" or ctx.hidden or text:sub(1, 1) == "/" then return end
  local line, err = braces.line(text)
  if line == text then return end
  rune.input.echo(text)
  rune.history.add(text)
  if line then rune.send(line)
  else util.warn("[alias] " .. err .. " - nothing sent.") end
  return false
end, { name = "alias_braces", priority = 60 })

return braces
