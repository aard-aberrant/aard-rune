-- /alias: ad hoc aliases made at the keyboard, the
-- counterpart of /act (client/act/init.lua). Kept until /unalias in their own
-- file, private/clientdata/alias/aliases.txt in the config folder: one a line, as typed after /alias
-- ("gq = get all;put all bag"). Rewritten whole on each /alias or /unalias;
-- read at load, so a /reload or a restart brings them back, and a hand edit
-- takes effect at the next /reload. A line that won't read is reported and
-- not used, but stays in the file (first, before the working ones).
--   /alias                      the list, numbered
--   /alias <word> = <commands>  typing <word> sends <commands>
--   /unalias <n | word>         remove one (its number in the list, or its word)
-- In <commands>: ";" separates commands, %0 is everything typed after the
-- word, %1 %2 ... its words. With no %0-%9 in them, what's typed after the
-- word goes on the end (as Rune's own string aliases do): with
-- "bs = backstab", "bs orc" sends "backstab orc". {key} is filled by the
-- filler a game layer registers (alias.filler(fn): fn(cmds) -> the
-- commands, or nil after a warning - nothing sent); none registered: sent
-- as typed. Here modules/core/player fills it from your character's
-- values in private/playerdata/characters/<name>/character.lua: "/alias lt = wear {light}",
-- "{heal.item}" for a field of a table.
-- The commands go as if typed: returned to Rune, which splits them at ";",
-- runs them through aliases (so one can use another) and stops a loop;
-- { } and #N as in a typed line (client/alias/braces.lua). {key} is
-- one word, so one word in braces is read as a key: "defer wake", no braces.
-- Only these: an alias made in the config (a module's: su, combat's
-- k ...) can't be replaced or removed here. The same word again replaces
-- its commands.
-- Cost: one entry in Rune's exact-alias table each - looked up only when
-- you type a command; nothing per line.

local util = require("client.util")
local braces = require("client.alias.braces")   -- { } and #N, typed lines too
local say, warn = util.say, util.warn

local alias = {}
local list = {}   -- { word, cmds, handle }, in the order made
local unread = {} -- the file's lines that won't read, as they are: written back

-- {key}: the game layer's filler (core/player's), or the text as it is
local fill = function(cmds) return cmds end
function alias.filler(fn) fill = fn end
local FILE = util.clientdata("alias") .. "/aliases.txt"

local function find(word)
  for i, a in ipairs(list) do
    if a.word == word then return i end
  end
end

-- cmds with what was typed after the word
local function expand(cmds, args)
  args = util.trim(args or "")
  if not cmds:find("%%%d") then
    return args ~= "" and (cmds .. " " .. args) or cmds
  end
  local w = {}
  for word in args:gmatch("%S+") do w[#w + 1] = word end
  return (cmds:gsub("%%(%d)", function(n)
    n = tonumber(n)
    return n == 0 and args or w[n] or ""
  end))
end

-- Make (or replace) one; nil and why if the word is taken by the config
local function add(word, cmds)
  local i = find(word)
  if not i and rune.alias.get(word) then
    return nil, "\"" .. word .. "\" is an alias of the config already"
  end
  local ok, err = braces.line(cmds)
  if not ok then return nil, err end
  -- {key} filled before what's typed goes in (braces typed stay as typed)
  local h = rune.alias.exact(word, function(args)
    local filled = fill(cmds)
    if not filled then return end   -- it said which; nothing sent
    local line, why = braces.line(expand(filled, args))
    if not line then warn("[alias] " .. word .. ": " .. why .. " - nothing sent."); return end
    return line
  end, { group = "alias" })
  local a = { word = word, cmds = cmds, handle = h }
  if i then list[i] = a else list[#list + 1] = a end   -- Rune replaced the old one (same word)
  return a
end

-- "<word> = <commands>": nil if it isn't that shape
local function split(text)
  local word, cmds = util.trim(text):match("^(%S+)%s+=%s+(.+)$")
  if not word then return nil end
  return word, util.trim(cmds)
end

-- The whole file, after each change (util.write_file: a .tmp renamed over it)
local function save()
  return util.write_file(FILE, function(fh)
    local ok, err = true, nil
    for _, l in ipairs(unread) do   -- first: a later line for the same word wins
      if ok then ok, err = fh:write(l, "\n") end
    end
    for _, a in ipairs(list) do
      if ok then ok, err = fh:write(a.word, " = ", a.cmds, "\n") end
    end
    return ok, err
  end, "[alias]")
end

-- Back at load (a start or a /reload): alias.load(), which init.lua calls
-- after the modules have loaded - their aliases are made first, so a clash
-- leaves the config's in place
function alias.load()
  local fh = io.open(FILE, "r")
  if fh then
    local n = 0
    for line in fh:lines() do
      n = n + 1
      if not util.blank(line) then
        local word, cmds = split(line)
        local a, err
        if word then a, err = add(word, cmds) else err = "not <word> = <commands>" end
        if not a then
          unread[#unread + 1] = line
          warn("[alias] aliases.txt line " .. n .. " not used (" .. err .. "): " .. line)
        end
      end
    end
    fh:close()
  end
end

rune.command.add("alias", function(args)
  args = util.trim(args)
  if args == "" then
    if not list[1] then say("[alias] none - /alias <word> = <commands> makes one."); return end
    say("[alias] your aliases (/unalias <n> removes one):")
    for i, a in ipairs(list) do say(string.format("  %d. %s = %s", i, a.word, a.cmds)) end
    return
  end
  local word, cmds = split(args)
  if not word then
    warn("[alias] /alias <word> = <commands> (; between commands, %0 all typed after it, %1 %2 its words).")
    return
  end
  local replaced = find(word) ~= nil
  local a, err = add(word, cmds)
  if not a then warn("[alias] can't make it: " .. err .. "."); return end
  local kept = save()
  say("[alias] " .. (replaced and "replaced: " or "made: ") .. a.word .. " = " .. a.cmds
    .. (kept and "" or "  (until the next /reload: not saved)"))
end, "your own aliases, kept until /unalias: list them, or make one: /alias <word> = <commands> (; between, %0 all after it, %1 %2 its words)")

rune.command.add("unalias", function(args)
  args = util.trim(args)
  local i = tonumber(args) or find(args)
  local a = i and list[i]
  if not a then
    warn("[alias] /unalias: no alias " .. (args ~= "" and ("\"" .. args .. "\"") or "given") .. " of yours - /alias lists them.")
    return
  end
  a.handle:remove()
  table.remove(list, i)
  local kept = save()
  say("[alias] removed: " .. a.word .. " = " .. a.cmds .. (kept and "" or "  (until the next /reload: not saved)"))
end, "remove an alias made with /alias (only those): /unalias <n | word>")

return alias
