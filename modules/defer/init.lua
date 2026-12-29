-- defer (require("modules.defer")): your commands held for the end of a fight.
--   defer <command>    not fighting: sent now. Fighting (state 8): held for
--                      the first GMCP char.status that isn't (game.defer)
--   defer {a; b}       several (client/alias/braces.lua): what's outside the
--                      braces goes now -
--                        autoassist off; defer {c armor; autoassist on}
--                      Another defer while some are held adds to them, in
--                      order; the same one again is kept once
--   defer -once ...    never sent again if it fails (below)
--   defer queue, dq    what's held, in the order it will go (defer alone too)
--   defer pop          drop the last one held (all of a {a; b})
--   defer clear        drop them all
-- A command of the game's with one of those names: in braces, defer {pop}.
--
-- After the fight each one goes through whole or stays held whole: its
-- commands are sent one at a time, each after the game has answered the one
-- before (a hidden game echo, {defer <n>}, sent behind it), and it's
-- off the list when the last has gone through. It fails, and is sent again
-- from its first command after the next fight, when
--   - the game refuses a command (REFUSED below: the texts known), or
--   - a fight starts before its last command is sent, or
--   - no answer comes in LOST seconds.
-- So the "autoassist on" at its end waits until all before it went through;
-- commands before the one that failed are sent again. At most one try a
-- fight, so a command that can never work isn't sent over and over.
-- Only for what was held in a fight: a defer typed out of one is just its
-- commands, sent at once - not listed, watched or sent again.
-- -once: held, then sent all together, not watched.
--
--   defer.add(text, retry)  for modules (spellup): text as after "defer",
--                           retry false for -once
--   defer.has(text)         true while the same commands are held
-- h and su are made of it (modules/queueheal, modules/spellup).
-- Sent with rune.send, so your aliases work in it. A /reload drops what's
-- held; so does a disconnect, which says what.
-- Cost: exact aliases; two triggers only while one is being sent, a GMCP
-- handler only while a failed one waits for the next fight to start.
local util = require("client.util")
local game = require("modules.core.game")   -- fighting, game.defer
local braces = require("client.alias.braces")

local say, trim = util.say, util.trim

local defer = {}

local KEY = "defer"
local LOST = 30
-- The game's refusals: kind, text. The first seen live by queueheal's h, the
-- second by autohunt (modules/hunt/init.lua)
local REFUSED = {
  { "starts", "You can't concentrate enough to cast '" },
  { "exact", "Not while you are fighting!" },
}

local held = {}   -- in order: { text = as typed, cmds = { for rune.send }, retry = }
local now         -- being sent: { item =, i = its command, todo = the items after it, refused = }
local mark = 0    -- the last {defer <n>} sent
local lost = util.slot()
local watching = {}   -- the refusal triggers

local function texts()
  local out = {}
  for i, h in ipairs(held) do out[i] = h.text end
  return table.concat(out, " | ")
end

local function index(item)
  for i, h in ipairs(held) do if h == item then return i end end
end

local function stop_sending()
  now = nil
  lost.stop()
  for _, t in ipairs(watching) do t:remove() end
  watching = {}
end

local send_all, next_command

-- What's held goes after this fight; not in one (a fight the game knows of
-- and GMCP hasn't told, or a failure that wasn't a fight's): after the next
local fight_wait
local function arm()
  if game.state == 8 then
    game.defer(KEY, function() send_all(held) end)
  elseif not fight_wait then
    fight_wait = rune.gmcp.on("char.status", function()
      if game.state ~= 8 then return end
      fight_wait:remove(); fight_wait = nil
      if held[1] then arm() end
    end, { name = "defer_fight" })
  end
end

rune.hooks.on("disconnected", function()
  stop_sending()
  if held[1] then say("[defer] disconnected - dropped: " .. texts()) end
  held = {}
end, { name = "defer_drop" })

local function next_item()
  local todo = now.todo
  while true do
    local item = table.remove(todo, 1)
    if not item then break end
    if index(item) then   -- not popped meanwhile
      if game.state == 8 then break end
      if item.retry then
        now.item, now.i = item, 0
        next_command()
        return
      end
      table.remove(held, index(item))
      for _, c in ipairs(item.cmds) do rune.send(c) end
    end
  end
  stop_sending()
  if held[1] then arm() end
end

local function failed(why)
  say("[defer] " .. why .. " - held for the next fight's end: " .. now.item.text)
  next_item()
end

function next_command()
  local item = now.item
  now.i, now.refused = now.i + 1, false
  local c = item.cmds[now.i]
  if not c then
    table.remove(held, index(item))
    next_item()
    return
  end
  if game.state == 8 then failed("a fight started"); return end
  mark = mark + 1
  local n = mark
  -- waits longer than LOST: a late one is still hidden
  util.await("exact", "{defer " .. n .. "}", function(_, ctx)
    if now and now.mark == n then
      if now.refused then failed("refused") else next_command() end
    end
    return util.hide(ctx)   -- with the blank line the game sends after it
  end, "defer_mark_" .. n, LOST * 4)
  now.mark = n
  lost.start(LOST, function()
    if now and now.mark == n then failed("no answer in " .. LOST .. " s") end
  end)
  rune.send(c)
  rune.send_raw("echo {defer " .. n .. "}")
end

function send_all(items)
  local todo = {}
  for i, item in ipairs(items) do todo[i] = item end
  if now then   -- one is being sent: these after it
    for _, item in ipairs(todo) do now.todo[#now.todo + 1] = item end
    return
  end
  now = { todo = todo }
  for i, r in ipairs(REFUSED) do
    watching[i] = rune.trigger[r[1]](r[2], function() if now then now.refused = true end end, { name = "defer_refused_" .. i })
  end
  next_item()
end

-- Drop held[i]; the rest of what's being sent goes on without it
local function drop(i)
  local item = table.remove(held, i)
  if now and now.item == item then next_item() end
  if not held[1] then game.defer_cancel(KEY) end
  return item
end

local function find(cmds)
  local s = table.concat(cmds, "\n")
  for _, h in ipairs(held) do
    if table.concat(h.cmds, "\n") == s then return h end
  end
end

function defer.has(text)
  local cmds = braces.list(text)
  return cmds ~= nil and find(cmds) ~= nil
end

function defer.add(text, retry)
  text, retry = trim(text), retry ~= false
  local cmds, err = braces.list(text)
  if not cmds then util.warn("[defer] " .. err .. " - nothing sent."); return end
  if game.state ~= 8 then
    for _, c in ipairs(cmds) do rune.send(c) end
    return
  end
  local item = find(cmds)
  local again = item ~= nil
  if item then item.retry = retry
  else held[#held + 1] = { text = text, cmds = cmds, retry = retry } end
  arm()
  say("[defer] " .. (again and "already held: " or "held for the fight's end" .. (retry and ": " or ", once: ")) .. text)
end

local function queue()
  if not held[1] then say("[defer] nothing held."); return end
  say("[defer] held for the fight's end:")
  for i, h in ipairs(held) do say("  " .. i .. ". " .. h.text .. (h.retry and "" or "  (once)")) end
end

rune.alias.exact("dq", queue)
rune.alias.exact("defer", function(args)
  local text = trim(args)
  if text == "" or text == "queue" then queue(); return end
  if text == "pop" or text == "clear" then
    if not held[1] then say("[defer] nothing held."); return end
    if text == "pop" then say("[defer] dropped: " .. drop(#held).text)
    else
      say("[defer] dropped: " .. texts())
      held = {}
      stop_sending()
      game.defer_cancel(KEY)
    end
    return
  end
  local rest = text:match("^%-once%f[%s{%z]%s*(.*)$")
  defer.add(rest or text, not rest)
end)

-- Help (client/help.lua): /help
local help = require("client.help")
help.add("defer", "defer [-once] <command | {a; b}>", "hold a command, or several in braces, until the fight ends - just sent if you're not fighting. If the game refuses one after the fight, or another fight starts first, all of it is sent again after the next fight; -once: it isn't")
help.add("defer queue", "defer queue | dq", "what defer holds, in the order it will go")
help.add("defer pop", "defer pop | clear", "drop the last one held, or all of them")

return defer
