-- Helpers shared by every file (require("client.util")).

local util = {}

-- Messages: news, a problem, an error - their colors are theme.news,
-- warn and error (display/theme.lua)
local theme = require("client.ui.theme")
function util.say(s) rune.echo(theme.news(s)) end
function util.warn(s) rune.echo(theme.warn(s)) end
function util.err(s) rune.echo(theme.error(s)) end

-- Replace a pane's text - only when it differs from what was last put
-- there, so a redraw that changes nothing costs one string compare
local shown = {}
-- Triggers, from Rune's source (lua/core/50_triggers.lua, matcher.go) and
-- benchmarks of this config: every enabled trigger is matched
-- in Go against every line; disabled ones are skipped. A line with any match at all goes through the
-- Lua dispatch (a line with none, and no open span, skips Lua). So no
-- catch-all stays on: a block is a span (rune.trigger opts.span, e.g. the
-- minimap), and a reader is on only while it's needed (util.group,
-- util.await, util.eat_blanks below). A catch-all is starts("") (a regex
-- ".*" costs ~0.5 us more a line); a pattern that can't be anchored with a
-- literal start (^.+, (\w+) ..., an alternation) is contains/starts plus a
-- check in Lua - those ran 600-1300 ns a line, anchored ones 10-90. Adding
-- or removing a trigger rebuilds the matcher; enabling or disabling one only
-- resyncs it, so a trigger toggled often stays registered and is switched
-- (util.group, autocast's).

function util.pane(name, text)
  if shown[name] == text then return end
  shown[name] = text
  rune.pane.replace(name, text)
end

-- The terminal bell. Straight to the terminal - rune.echo drops it (tried)
function util.beep() io.write("\7"); io.flush() end

-- A desktop notification: OSC 9, which the terminal shows as one (macterm
-- does). Under tmux it's wrapped to pass through (needs tmux's
-- allow-passthrough on). Straight to the terminal, like beep. Control
-- characters are dropped so text can't end the sequence early
function util.notify(text)
  local osc = "\27]9;" .. (text:gsub("%c", "")) .. "\7"
  if os.getenv("TMUX") then osc = "\27Ptmux;" .. (osc:gsub("\27", "\27\27")) .. "\27\\" end
  io.write(osc); io.flush()
end

-- Text without leading and trailing spaces ("" for nil)
function util.trim(s) return (s or ""):match("^%s*(.-)%s*$") end

-- Nothing but spaces
function util.blank(s) return s:match("^%s*$") ~= nil end

-- Write a file safely: write(fh) fills a .tmp file, which is then renamed
-- over `path`, so a failed write never leaves half a file. Any write that
-- fails (a full disk) keeps the old file and is an error naming the file and
-- why. write gets a stand-in for the file with write alone. `who` starts the
-- error line ("[map]"). Returns true when written, else false
-- Logs (dps.log, pup.log): one line appended per entry, in Rune's state
-- directory (rune.state_dir: --state-dir, RUNE_STATE_DIR, else
-- $XDG_STATE_HOME/rune or ~/.local/state/rune) - logs aren't config, so
-- not in rune.config_dir. Worked out here on a Rune without it (init.lua's
-- RUNE_MIN reports that build). The folder isn't made: a
-- missing one is an error (make it by hand: mkdir -p ~/.local/state/rune).
--   util.dir_exists(path)              true if path is an existing folder
--   util.append_log(name, line, who)   true if written
--   util.append_file(path, line, who)  the same for any file (private/moduledata/map/mapnames.log)
--   util.log_tail(name, n)             the last n lines, newest first ({} if none)
util.state_dir = rune.state_dir
  or (os.getenv("XDG_STATE_HOME") or ((os.getenv("HOME") or ".") .. "/.local/state")) .. "/rune"
-- Your own files - not shared, not in git (.gitignore): private/ in the
-- config folder - playerdata/ (modules/core/player/init.lua's), moduledata/
-- and clientdata/ (below), areas/, display/. Not made here: a missing one
-- is an error
util.private = rune.config_dir .. "/private"
-- The data a module keeps, in a folder of its own named after it:
-- util.moduledata("pnotes") is private/moduledata/pnotes; the client's tools
-- likewise in clientdata (util.clientdata("alias")). Not made here either
function util.moduledata(name) return util.private .. "/moduledata/" .. name end
function util.clientdata(name) return util.private .. "/clientdata/" .. name end
-- "path/." opens only if path is a folder (Go's os.Rename refuses a
-- folder onto itself, so the rename trick doesn't work under Rune)
function util.dir_exists(path)
  local fh = io.open(path .. "/.", "r")
  if fh then fh:close() end
  return fh ~= nil
end
-- An open file whose failed writes are noted: an object with write, and a
-- function that closes it and returns the first error, or nil. Only a call
-- that says why counts as failed (what a call that worked returns differs
-- between Lua builds). The flush reports what the writes left in the buffer
local function checked(fh)
  local first
  local function note(ok, err)
    if not ok and err and not first then first = tostring(err) end
  end
  local out = {}
  function out:write(...)
    note(fh:write(...))
    return self
  end
  return out, function()
    note(fh:flush())
    note(fh:close())
    return first
  end
end
function util.append_file(path, line, who)
  local fh, err = io.open(path, "a")
  if not fh then
    util.err(who .. " can't append to " .. path .. ": " .. tostring(err))
    return false
  end
  local out, why = checked(fh)
  out:write(line, "\n")
  err = why()
  if err then util.err(who .. " can't append to " .. path .. ": " .. err); return false end
  return true
end
function util.append_log(name, line, who)
  if not util.dir_exists(util.state_dir) then
    util.err(who .. " can't log: " .. util.state_dir .. " doesn't exist (mkdir -p it).")
    return false
  end
  return util.append_file(util.state_dir .. "/" .. name, line, who)
end
function util.log_tail(name, n)
  local fh = io.open(util.state_dir .. "/" .. name, "r")
  if not fh then return {} end
  local ring, i = {}, 0
  for line in fh:lines() do
    if line ~= "" then i = i + 1; ring[(i - 1) % n + 1] = line end
  end
  fh:close()
  local out = {}
  for k = i, math.max(1, i - n + 1), -1 do out[#out + 1] = ring[(k - 1) % n + 1] end
  return out
end

function util.write_file(path, write, who)
  local tmp = path .. ".tmp"
  local fh, err = io.open(tmp, "w")
  if not fh then
    util.err(who .. " can't write " .. tmp .. ": " .. tostring(err))
    return false
  end
  local out, why = checked(fh)
  write(out)
  err = why()
  if err then
    os.remove(tmp)
    util.err(who .. " can't write " .. path .. ": " .. err .. " - the old file is kept.")
    return false
  end
  local ok, rerr = os.rename(tmp, path)
  if not ok then util.err(who .. " can't replace " .. path .. ": " .. tostring(rerr)) end
  return ok == true
end

-- Half a line, hidden while something hides lines. When a packet ends
-- mid-line, Rune shows that half at once, as a temporary row at the foot of
-- the main pane, before any output trigger sees it (session.go: the partial
-- line goes to the prompt overlay, and only "prompt" triggers see it). The
-- whole line then replaces it - and if a hider hides that line, the row
-- comes and goes: the main pane jumps a row and back. So while any hider
-- is on, the half line isn't shown (it shows when complete, if it isn't
-- hidden - so a hider on too long only delays a half line, never loses it). A confirmed prompt (GA/EOR) is never touched. The prompt pass
-- sees only those half lines and prompts, never ordinary lines, so this one
-- stays registered. util.hider(fn): fn() is true while its owner hides
-- lines; returns a function that removes it (a zone script's, as it ends)
local hiders = {}
function util.hider(fn)
  hiders[#hiders + 1] = fn
  return function()
    for i, f in ipairs(hiders) do
      if f == fn then table.remove(hiders, i); return end
    end
  end
end
rune.trigger.starts("", function(_, ctx)
  if ctx.confirmed then return end
  for _, on in ipairs(hiders) do
    if on() then return false end
  end
end, { name = "util_hide_partial", on = "prompt" })

-- Triggers switched on and off together: declared once, disabled while
-- off. Rune's matcher skips disabled triggers, so an off group
-- costs nothing per line.
--   local g = util.group(hides)   hides: true for a group that hides lines
--   g.add(kind, pattern, fn, opts)   kind: regex, exact, starts, contains
--   g.set(on)    g.is_on()
function util.group(hides)
  local list, on = {}, false
  local g = {}
  function g.add(kind, pattern, fn, opts)
    local t = rune.trigger[kind](pattern, fn, opts)
    if not on then t:disable() end
    list[#list + 1] = t
  end
  function g.set(v)
    v = not not v
    if v == on then return end
    on = v
    for _, t in ipairs(list) do
      if on then t:enable() else t:disable() end
    end
  end
  function g.is_on() return on end
  if hides then util.hider(g.is_on) end
  return g
end

-- Hide the blank line(s) the game sends after a line a trigger has just
-- hidden. `clean` is that line's text, so the eater skips
-- it if it sees it (it can, when the eater was on already). Off again at
-- the first line that isn't blank. The eater is enabled only while it's eating
local eat_skip
local eater = util.group(true)
eater.add("starts", "", function(_, ctx)
  local clean = ctx.line:clean()
  if clean == eat_skip then eat_skip = nil; return end
  if util.blank(clean) then return false end
  eater.set(false)
end, { name = "util_eat_blanks", priority = 5 })
function util.eat_blanks(clean) eat_skip = clean; eater.set(true) end

-- A trigger's line hidden, with the blank line(s) after it: return util.hide(ctx)
function util.hide(ctx) util.eat_blanks(ctx.line:clean()); return false end

-- Seconds as m:ss ("1:23", "75:00")
function util.clock(secs) return string.format("%d:%02d", math.floor(secs / 60), secs % 60) end

-- A whole number with thousands commas: 1234567 -> "1,234,567", -12345 -> "-12,345"
function util.commas(n)
  local s, k = tostring(math.floor(n))
  repeat s, k = s:gsub("^(-?%d+)(%d%d%d)", "%1,%2") until k == 0
  return s
end

-- A ";"-joined line's commands, trimmed, empty ones dropped:
-- "get a; hold a;;enter" -> { "get a", "hold a", "enter" }
function util.split(s)
  local out = {}
  for raw in (s .. ";"):gmatch("([^;]*);") do
    local c = util.trim(raw)
    if c ~= "" then out[#out + 1] = c end
  end
  return out
end

-- A timer slot: start(secs, fn) cancels the slot's waiting timer (Rune's
-- timer handles) and starts a new one, stop() cancels it - no generation
-- counter for a stale timer to check
--   local t = util.slot(name)   -- name (optional): what /timers shows for it -
--                               -- unique: Rune replaces a timer of the same name
--   t.start(secs, fn)    t.stop()    t.running()
-- secs below 0 is 0 (runs just after this handler): a timer already due
-- (client/alarm/init.lua's after a restart) asks for less, and Rune refuses a
-- negative delay (0 is allowed)
function util.slot(name)
  local h
  local s = {}
  local opts = name and { name = name }
  function s.start(secs, fn)
    if h then h:cancel() end
    local mine
    mine = rune.timer.after(math.max(secs, 0), function()
      if h == mine then h = nil end
      fn()
    end, opts)
    h = mine
  end
  function s.stop() if h then h:cancel(); h = nil end end
  function s.running() return h ~= nil end
  return s
end

-- A one-off reply: a rune.trigger[kind] (exact, starts, contains) on
-- pattern that exists only until its first match (Rune's once) or `secs`
-- (default 10) - for a reply to something just sent. fn(m, ctx) is the
-- trigger's function, its return value the trigger's. A second call with
-- the same name replaces a waiting one
local awaiting = {}   -- name -> { trigger, timer }
function util.await(kind, pattern, fn, name, secs)
  local old = awaiting[name]
  if old then old[1]:remove(); old[2]:cancel() end
  local w
  w = {
    rune.trigger[kind](pattern, function(m, ctx)
      if awaiting[name] == w then awaiting[name] = nil; w[2]:cancel() end
      return fn(m, ctx)
    end, { name = name, once = true }),
    rune.timer.after(secs or 10, function()
      if awaiting[name] == w then awaiting[name] = nil; w[1]:remove() end
    end),
  }
  awaiting[name] = w
end

-- Replies due: the game answers commands in the order they were sent, so a
-- module that hides the reply to its own command, and shows it to the same
-- one typed, notes each as it's sent and takes the first at each reply.
--   local q = util.replies(on_drop)
--   q.add(hide, data)   one sent: hide its reply (true) or show it (false);
--                       data: anything the reply needs
--   q.take()            a reply starts: the first, { hide =, data = }, off
--                       the queue; nil when none is due
--   q.first()           the first, left in; nil when none is due
--   q.hides()           the next reply is one to hide
--   q.clear()           none due any more
-- A disconnect clears every queue - those replies won't come, and one left
-- in would hide the next one you ask for - and so calls on_drop(list), with
-- what was due (empty when none was): put back what a reply half read
-- changed. Cost: nothing per line; a table per command sent
local queues = {}
function util.replies(on_drop)
  local list = {}
  local q = {}
  function q.add(hide, data) list[#list + 1] = { hide = hide and true or false, data = data } end
  function q.take() return table.remove(list, 1) end
  function q.first() return list[1] end
  function q.hides() return list[1] ~= nil and list[1].hide end
  function q.clear()
    local was = list
    list = {}
    if on_drop then on_drop(was) end
  end
  queues[#queues + 1] = q
  return q
end
rune.hooks.on("disconnected", function()
  for _, q in ipairs(queues) do
    local ok, err = pcall(q.clear)
    if not ok then util.err("[util] dropping the replies due: " .. tostring(err)) end
  end
end, { name = "util_replies_drop" })

-- A hidden data reply: the game's tagged blocks - {eqdata} ... {/eqdata},
-- {invdata <id>} ... {/invdata} - read a line at a time and kept out of sight.
--   local ask = util.block("invdata")
--   ask(cmd, row, done, who)
--     sends cmd; row(clean) for each line between the tags; done(true) at
--     the closing tag; done(nil) after a warning naming who when it hasn't
--     come in 10 s. Returns false (after a warning) if one is already out.
-- The opening tag ("{invdata" then "}" or a space), the rows and the
-- closing tag are hidden, with the blank after; lines before the opening
-- tag pass untouched.
-- Cost: one catch-all per block kind, disabled - nothing per line - except
-- while its reply is out (util.group, which also keeps a half line from
-- flickering meanwhile: util.hider).
local BLOCK_SECS = 10
function util.block(tag)
  local head, tail = "{" .. tag, "{/" .. tag .. "}"
  local cur   -- { row, done, inside } while a reply is out
  local g = util.group(true)
  local timer = util.slot()
  local function finish(ok)
    g.set(false)
    timer.stop()
    local c = cur
    cur = nil
    if c then c.done(ok) end
  end
  g.add("starts", "", function(_, ctx)
    local c = cur
    if not c then return end
    local clean = ctx.line:clean()
    if not c.inside then
      local after = clean:sub(#head + 1, #head + 1)
      if clean:sub(1, #head) ~= head or (after ~= "}" and after ~= " ") then return end
      c.inside = true
      return false
    end
    if clean == tail then finish(true); return util.hide(ctx) end
    c.row(clean)
    return false
  end, { name = "block_" .. tag, priority = 5 })
  return function(cmd, row, done, who)
    if cur then util.warn(who .. " still waiting for " .. tag .. "."); return false end
    cur = { row = row, done = done }
    g.set(true)
    timer.start(BLOCK_SECS, function()
      if not cur then return end
      util.warn(who .. " no reply to " .. cmd .. " in " .. BLOCK_SECS .. " s.")
      finish(nil)
    end)
    rune.send_raw(cmd)
    return true
  end
end

-- Plain text word-wrapped to lines of at most w characters; a word longer
-- than w is cut. A width under 1 (or none): no lines - the cutting loop
-- below would never end, and under LuaJIT the watchdog can't stop it
function util.wrap(text, w)
  if not w or w < 1 then return {} end
  local lines, cur = {}, ""
  for word in text:gmatch("%S+") do
    if cur == "" then
      cur = word
    elseif #cur + 1 + #word <= w then
      cur = cur .. " " .. word
    else
      lines[#lines + 1] = cur
      cur = word
    end
    while #cur > w do
      lines[#lines + 1] = cur:sub(1, w)
      cur = cur:sub(w + 1)
    end
  end
  if cur ~= "" then lines[#lines + 1] = cur end
  return lines
end

-- A data file (a .lua file that returns a table), or nil after an error line
function util.load_data(path)
  local ok, t = pcall(dofile, path)
  if ok and type(t) == "table" then return t end
  util.err("[util] can't load " .. path .. ": " .. tostring(t))
  return nil
end

-- A data file that may be missing:
--   util.read_data(path)   its table; or nil, why, and true if there is no
--                          such file (false: it's there but can't be read)
--   util.own_data(path, who, commands)
--                          for the module that owns the file and rewrites it:
--                          its table, {} when there's no file yet (a first
--                          use). Broken, or its folder missing: an error, so
--                          the module doesn't load and can't write over what
--                          the file holds (init.lua reports it). Each name
--                          in `commands` then says the same when typed, and
--                          isn't sent to the game. Call it before anything
--                          is registered
function util.read_data(path)
  local fh, err, code = io.open(path, "r")
  if not fh then
    err = tostring(err)
    return nil, err, code == 2 or err:lower():find("no such file", 1, true) ~= nil
  end
  fh:close()
  local ok, t = pcall(dofile, path)
  if ok and type(t) == "table" then return t end
  return nil, ok and (path .. " doesn't return a table") or tostring(t), false
end
function util.own_data(path, who, commands)
  local t, err, missing = util.read_data(path)
  if t then return t end
  if missing then
    local dir = path:match("^(.*)/[^/]*$")
    if util.dir_exists(dir) then return {} end
    err = "the folder " .. dir .. " doesn't exist (mkdir -p it)"
  end
  local msg = who .. " not loaded: " .. err .. " - fix it, then /reload."
  for _, name in ipairs(commands or {}) do
    rune.alias.exact(name, function() util.err(msg) end)
  end
  error(msg, 0)
end

-- Kept over a /reload, in memory: rune.session (Rune's Go side - survives
-- /reload, gone at exit; never written to disk). Its values are strings, so a table goes as a Lua literal.
--   util.keep(key, v)   v: a table of strings, numbers, booleans and tables
--                       (keys too); nil deletes it
--   util.kept(key)      the value, or nil
local function lit(v, out)
  local t = type(v)
  if t == "table" then
    out[#out + 1] = "{"
    for k, x in pairs(v) do
      out[#out + 1] = "["; lit(k, out); out[#out + 1] = "]="; lit(x, out); out[#out + 1] = ","
    end
    out[#out + 1] = "}"
  elseif t == "string" then out[#out + 1] = string.format("%q", v)
  elseif t == "number" then
    out[#out + 1] = v ~= v and "0/0" or v == math.huge and "1/0" or v == -math.huge and "-1/0"
      or string.format("%.17g", v)
  elseif t == "boolean" then out[#out + 1] = tostring(v)
  else out[#out + 1] = "nil" end
end
function util.keep(key, v)
  if v == nil then rune.session.delete(key); return end
  local out = {}
  lit(v, out)
  rune.session.set(key, table.concat(out))
end
function util.kept(key)
  local s = rune.session.get(key)
  if type(s) ~= "string" then return nil end
  local f = loadstring("return " .. s)
  if not f then return nil end
  setfenv(f, {})
  local ok, v = pcall(f)
  if ok then return v end
  return nil
end

-- A mob's likely keywords from its full name, best first, for where, k and
-- the like. The article and small words go, commas too
-- ("a hatchling of the wyrm" -> "hatchling wyrm"); then come its leading
-- words from the first one up, then each later word alone from the last.
-- "big red dragon": big red dragon, big, big red, dragon, red. The game
-- only matches a mob's real keywords, so each is a guess - where.probe
-- tries them with where until one names the mob
local STOP = { of = 1, the = 1, ["and"] = 1, ["in"] = 1, on = 1, at = 1, to = 1,
               ["for"] = 1, de = 1, la = 1, a = 1, as = 1 }

function util.mob_keywords(name)
  local words = {}
  for w in name:gsub(",", ""):gmatch("%S+") do words[#words + 1] = w end
  if words[1] and ({ a = 1, an = 1, the = 1 })[words[1]:lower()] and #words > 1 then
    table.remove(words, 1)
  end
  local kept = {}
  for i, w in ipairs(words) do
    if i == 1 or i == #words or not STOP[w:lower()] then kept[#kept + 1] = w end
  end
  local tries = { table.concat(kept, " ") }
  for n = 1, #kept - 1 do tries[#tries + 1] = table.concat(kept, " ", 1, n) end
  if #kept > 1 then
    for i = #kept, 2, -1 do tries[#tries + 1] = kept[i] end
  end
  return tries
end

-- The Rune build, by its version (version numbers, not
-- probing for functions). rune.version is what the build was stamped with:
-- a Makefile build of upstream main, git describe ("v0.13.1-13-g7a6e5a6":
-- the last tag and the commits since it; "-dirty" after local changes); a
-- release, "0.13.1"; a plain go build, "0.1.0-dev" - no telling what it
-- has, so older than any minimum. A clone missing the newest tags reports
-- an older tag (git fetch --tags origin, then rebuild).
--   util.rune_at_least(min)     true if this build is min or newer
--   util.need_rune(min, why)    raises if not - at a module's top, so only
--                               that module fails to load (init.lua's
--                               include reports it)
-- min: a tag ("v0.13.2") or a tag and commits since ("v0.13.1-13"); a new
-- tag is newer than any commits after the one before.
-- Cost: rune.version parsed once, here; a compare of 4 numbers a call
local function version_parts(v)
  local a, b, c = v:match("^v?(%d+)%.(%d+)%.(%d+)")
  if not a then return nil end
  local n = v:match("^v?%d+%.%d+%.%d+%-(%d+)%-g%x+") or v:match("^v?%d+%.%d+%.%d+%-(%d+)$")
  return { tonumber(a), tonumber(b), tonumber(c), tonumber(n or 0) }
end
local have_rune = version_parts(tostring(rune.version))

function util.rune_at_least(min)
  local want = version_parts(min)
  if not want then error("util.rune_at_least: not a version: " .. tostring(min), 2) end
  if not have_rune then return false end
  for i = 1, 4 do
    if have_rune[i] ~= want[i] then return have_rune[i] > want[i] end
  end
  return true
end

function util.need_rune(min, why)
  if util.rune_at_least(min) then return end
  error("Rune " .. tostring(rune.version) .. " is too old: needs " .. min .. " or newer"
    .. (why and (" (" .. why .. ")") or "") .. " - rebuild from upstream main", 2)
end

return util
