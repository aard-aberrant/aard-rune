-- Data files: a broken one stops its module and is never overwritten, a
-- missing one starts empty, a failed write keeps the old file
-- scenarios: owned map import dt spup player save lines writes, full (TMP on a small full disk)
T, ROOT = arg[1], arg[2]; local WHICH, TMP = arg[3], arg[4]
package.path = ROOT .. "/?.lua;" .. ROOT .. "/?/init.lua"
local fails, n = 0, 0
local function ok(c, m) n = n + 1; if not c then fails = fails + 1; print("  FAIL " .. m) end end
local CFG = TMP
local R = dofile(T .. "/mock.lua")
rune.config_dir = CFG; rune.state_dir = CFG .. "/state"
local pl = package.preload
local h = function() return { remove = function() end, enable = function() end, disable = function() end } end
rune.trigger.regex = h
rune.command = { add = function(n, fn) R.al["/" .. n] = fn end }
rune.hooks.disable = function() end
local kvs = {}; rune.session = { get = function(k) return kvs[k] end, set = function(k, v) kvs[k] = v end, delete = function(k) kvs[k] = nil end }
local ex = rune.alias.exact
rune.alias = setmetatable({ exact = function(n, fn) if fn then ex(n, fn) end return h() end, get = function(n) return R.al[n] end }, { __index = function() return h end })
local function auto(x) return setmetatable(x or {}, { __index = function() return function() end end }) end
local th; th = setmetatable({}, { __index = function(_, k) return setmetatable({}, { __call = function(_, s) return (k == "error" and "RED " or "") .. tostring(s) end }) end })
rawset(th, "define", function() return th end)
pl["client.ui.theme"] = function() return th end
pl["client.ui.view"] = function() return auto{ provides = function() return auto{} end } end
pl["client.help"] = function() return auto{} end
pl["modules.comms"] = function() return auto{} end
pl["modules.group"] = function() return true end
pl["client.alerts"] = function() return { alert = function(...) R.alert = table.concat({ ... }, " ") end } end
pl["modules.core.areas"] = function() return auto{ data = {} } end
pl["client.ui.format"] = function() return auto{ level = function() return function() return 1 end end } end
local eqd; pl["modules.core.invmon"] = function() return auto{ eqdata = function(cb) cb({ ["7"] = { name = "hat", loc = 1 } }); return true end } end
do local c = pl["client.ui.colors"](); pl["client.ui.colors"] = function() return setmetatable(c, { __index = function() return function(x) return tostring(x or "") end end }) end end
R.game.on_login = function() end; R.game.name = "fake"; R.game.level = 10
require("client.alerts")
local P = CFG .. "/private/"
local function put(f, s) local fh = assert(io.open(P .. f, "w")); fh:write(s); fh:close() end
local function get(f) local fh = io.open(P .. f, "r"); if not fh then return nil end local s = fh:read("a"); fh:close(); return s end
local function mk(d) os.execute("mkdir -p '" .. P .. d .. "'") end
local function type_(cmd, args) R.took(); R.words(); if R.al[cmd] then R.al[cmd](args or "") else R.sent[1] = "TO GAME " .. cmd end end
local function fresh(...) for _, m in ipairs{...} do package.loaded[m] = nil end; R.al = {}; R.gm = {}; R.hk = {}; R.said = {} ; R.sent = {}; R.timers = {} end

local function owned(mod, dir, file, good, cmd, save_args, has)
  mk(dir); local f = dir .. "/" .. file
  local bad = good .. " oops {"
  put(f, bad); fresh(mod)
  local lok, err = pcall(require, mod)
  ok(not lok, mod .. " broken: doesn't load")
  ok(tostring(err):find(file, 1, true), mod .. " error names the file")
  type_(cmd, save_args)
  ok(get(f) == bad, mod .. " broken: file unchanged")
  ok(#R.sent == 0, mod .. " broken: command not sent to the game")
  ok(R.words():find("RED", 1, true), mod .. " broken: command says why")
  ok(#R.gm + #R.hk == 0, mod .. " broken: nothing left registered " .. tostring(R.gm[1] and R.gm[1].p) .. " " .. tostring(err))
  put(f, good); fresh(mod); local g1, g2 = pcall(require, mod); ok(g1, mod .. " fixed: loads " .. tostring(g2))
  type_(cmd, save_args); local s = get(f)
  ok(s and s ~= good and s:find(has, 1, true), mod .. " fixed: old data kept on save")
  os.remove(P .. f); fresh(mod); ok(pcall(require, mod), mod .. " missing: loads")
  type_(cmd, save_args); ok(get(f), mod .. " missing: can save")
end
require("client.util")
local function spup_stubs()   -- what spup needs around it: a walk that arrives, a character's spup section
  package.loaded["modules.core.tags"] = auto{}; package.loaded["modules.travel"] = auto{}
  package.loaded["modules.spellup"] = { su = function() end }
  require("client.ui.colors").aard = setmetatable({}, { __index = function() return "" end })
  package.loaded["modules.core.player"] = auto{ get = function() return { room = 5, where = "here" } end }
end
if WHICH == "owned" then
  require("modules.core.player")
  owned("modules.pnotes", "moduledata/pnotes", "pnotes.lua", 'return { kers = { { "2026-01-01 10:00", "keepme" } } }', "pnote", "bob test", "keepme")
  owned("modules.inviter", "moduledata/inviter", "lists.lua", 'return { trusted = { "keepme" }, blacklist = {} }', "inviter", "trusted add bob", "keepme")
  owned("areas.soh", "areas/soh", "keywords.lua", 'return { keepme = "kw" }', "soh", "bob key", "keepme")
  local real = package.loaded["modules.core.player"]; spup_stubs()
  owned("modules.spup", "moduledata/spup", "blacklist.lua", 'return { "keepme" }', "spup", "blacklist add bob", "keepme")
  package.loaded["modules.core.player"] = real
  local a, e
  os.execute("rm -r '" .. P .. "moduledata/pnotes'"); fresh("modules.pnotes"); a, e = pcall(require, "modules.pnotes")
  ok(not a and e:find("mkdir", 1, true), "no folder: said")
elseif WHICH == "map" then
  mk("moduledata/map"); local f = "moduledata/map/aard.map"
  local parts = { "modules.map", "modules.map.store", "modules.map.labels", "modules.map.edit", "modules.map.plan", "modules.core.player" }
  local function load_() fresh(unpack(parts)); return pcall(require, "modules.map") end
  put(f, "garbage\n"); local a, e = load_()
  ok(not a and e:find("no rooms", 1, true), "no rooms: refused"); ok(#R.hk + #R.gm + #R.timers == 0, "nothing registered")
  ok(get(f) == "garbage\n", "unchanged")
  os.remove(P .. f); a, e = load_(); ok(a, "missing: loads " .. tostring(e)); if a then
    e.room_info({ num = 5, name = "New", zone = "z", terrain = "t", exits = { n = 6 } }); ok(e.save() and get(f):find("R\t5\tz", 1, true), "missing: saves") end
  put(f, "R\t1\tz\tt\t\t\tOne\nR\t2\tz\tt\t\t\tTwo\nX\t1\t2\tn\t\t\nX\t2\t1\ts\t\t\n")
  local lb = "moduledata/map/labels.lua"; local bad = "return { home = { 1 }, "
  put(lb, bad); local a2, M = load_(); ok(a2, "labels broken: map loads " .. tostring(M))
  R.words(); R.pass(4); ok(R.words():find("RED", 1, true) and R.alert:find("LABELS", 1, true), "labels: red line and alert")
  M.here = 1; M.label("cave"); M.unlabel("home"); M.list_labels(); ok(get(lb) == bad, "labels file unchanged")
  rune.input = { open_editor = function(t) return (t:gsub("labels: ", "labels: x"):gsub("note: ", "note: hi")), true end }
  M.edit(); ok(M.rooms[1].note == "" and get(lb) == bad, "map edit with labels: nothing applied")
  rune.input.open_editor = function(t) return (t:gsub("note: ", "note: hi")), true end
  M.edit(); ok(M.rooms[1].note == "hi" and get(lb) == bad, "map edit without labels: works")
  put(lb, "return { home = { 1 } }"); a2, M = load_(); M.here = 2; M.label("cave"); ok(get(lb):find("home", 1, true) and get(lb):find("cave", 1, true), "labels fixed: kept and added")
elseif WHICH == "import" then   -- map plan import: a CSV of exits
  mk("moduledata/map"); local f = "moduledata/map/aard.map"
  local before = "R\t1\tz\tt\t3\t\tOne\nX\t1\t2\tn\t\t\nX\t1\t2\tsay old\t\t\nR\t2\tz\tt\t\t\tTwo\n"
  put(f, before); local M = require("modules.map"); local plan = require("modules.map.plan").command
  put("moduledata/map/ex.csv", "# from,to,commands\r\n\r\n1,180,say glass, of water\r\n1, 2, open door ;enter hole;#arrive\n1,2,say old\n1,2,n\n"
    .. "77,2,say hi\n1,2,\n| z | One | 1 | say x | 2 |\n")
  R.took(); R.words(); plan("import ex"); local w = R.words()
  ok(w:find("2 put in the plan, 2 on the map already", 1, true), "counts: " .. w)
  ok(w:find("line 7: room 77 isn't on the map", 1, true) and w:find("line 8 isn't from,to,commands", 1, true) and w:find("line 9 isn't", 1, true), "left out ones said: " .. w)
  ok(w:find('exit "enter hole"  sends open door;enter hole;#arrive', 1, true), "several commands: the last names it")
  ok(not M.rooms[180] and not M.rooms[1].exits["say glass, of water"] and not M.dirty, "nothing written before apply")
  plan("import ex.csv"); ok(R.words():find("2 put in the plan", 1, true), "again, with .csv: the same two")
  plan("drop 2"); plan("apply")
  local e = M.rooms[1].exits["say glass, of water"]
  ok(e and e.to == 180 and e.cmds == "" and e.flags == "", "exit added, plain"); ok(M.rooms[180] and M.rooms[180].name == "", "its room added, unvisited")
  ok(not M.rooms[1].exits["enter hole"], "dropped one not written"); ok(R.took() == "", "nothing sent to the game")
  ok(M.save() and get(f):find("X\t1\t180\tsay glass, of water\t\t\n", 1, true) and get(f):find("R\t180\t", 1, true), "saved")
  M.room_info({ num = 180, name = "Beach", zone = "z", terrain = "t", exits = {} }); ok(M.rooms[180].name == "Beach", "filled in when visited")
  for _, bad in ipairs{ "", "../aard", "/etc/passwd", "a b" } do R.words(); plan("import " .. bad); ok(R.words():find("map plan import <file>", 1, true), "refused: " .. bad) end
  R.words(); plan("import nofile"); ok(R.words():find("can't read", 1, true), "no file: said")
elseif WHICH == "dt" then   -- dt before the game has answered the last one
  mk("playerdata/characters/fake"); put("playerdata/characters/fake/character.lua", 'return { eqbag = "bag" }')
  put("playerdata/characters/fake/weapons.lua", "return { primary = 9, types = { acid = 1, bash = 2, cold = 3 } }")
  local inv = { worn = { ["9"] = 24 } }; local fns = {}
  inv.on = function(fn) fns[#fns + 1] = fn end
  package.loaded["modules.core.invmon"] = setmetatable(inv, { __index = function() return function() end end })
  local function tag(action, id, loc) inv.worn[id] = action == 2 and loc or nil; for _, fn in ipairs(fns) do fn(action, id, loc) end end
  local function count(s, w) local c = 0; for _ in s:gmatch(w) do c = c + 1 end return c end
  require("modules.eq"); R.took(); R.words()
  for _ = 1, 4 do R.al.dt("next") end
  ok(R.took() == "get 1 bag|wield 1|get 2 bag|wield 2|get 3 bag|wield 3|get 1 bag|wield 1", "dt next x4 steps on, and wraps")
  tag(1, "9", 24); tag(2, "1", 24); R.took(); R.pass(6)
  R.words(); R.al.dt("acid"); ok(R.took() == "" and R.words():find("already wielded", 1, true), "confirmed: already wielded")
  R.al.dt("cold"); R.al.dt("cold"); ok(count(R.took(), "wield 3") == 1, "the same type twice at once: one swap")
  R.pass(6); R.al.dt("cold"); ok(count(R.took(), "wield 3") == 1, "it never came: asked again after 5 s")
  tag(1, "1", 24); tag(2, "3", 24); R.took(); tag(1, "3", 24); tag(2, "2", 24); R.took()
  R.al.dt("cold"); ok(count(R.took(), "wield 3") == 1, "another weapon wielded by hand since: swaps back")
elseif WHICH == "spup" then   -- the blacklist: at a smile, mid-session, kept over a reload
  mk("moduledata/spup"); spup_stubs(); R.game.room.num = 5
  local F = "moduledata/spup/blacklist.lua"
  local function said(w) return R.words():find(w, 1, true) ~= nil end
  local function smile(n) R.line(n .. " smiles at you.") end
  local function queue() R.words(); R.al.spq(""); return (R.words():gsub("%s+", " ")) end
  require("modules.spup")
  local function bl(a) R.words(); R.al.spup("blacklist " .. a) end
  bl(""); ok(said("blacklist: nobody."), "empty: nobody")
  bl("add BOB"); ok(said("Bob is on the blacklist."), "added"); ok(get(F):find('"bob"', 1, true), "saved")
  bl("add bob"); ok(said("already on"), "twice: said")
  bl("remove ann"); ok(said("Ann isn't on"), "not there: said")
  for _, bad in ipairs{ "add", "add a b", "add x1", "drop bob" } do bl(bad); ok(said("spup blacklist [add"), "refused: " .. bad) end
  R.al.spup("on"); R.line("Turning ON the gossip channel."); R.took(); R.words()
  smile("Bob"); ok(said("Bob smiled: blacklisted, not queued."), "a smile: said"); ok(R.took() == "", "nothing sent")
  smile("Bob"); ok(R.words() == "", "again: quiet")
  smile("Ann"); smile("Cat"); smile("Dan"); ok(queue():find("1. Cat 2. Dan", 1, true), "the others queue")
  bl("add cat"); ok(said("Cat taken off the queue - 1 waiting."), "added while waiting: off the queue")
  ok(queue():find("1. Dan", 1, true), "the rest stay")
  bl("add ann"); ok(said("Ann is being done now"), "added while being done: said")
  R.took(); R.pass(30); ok(R.took():find("spellup Ann", 1, true), "that one finishes")
  bl("remove cat"); smile("Cat"); ok(said("Cat queued"), "removed: queues again")
  fresh("modules.spup"); R.trigs = {}; require("modules.spup"); bl(""); ok(said("blacklist: Ann, Bob."), "kept over a reload")
elseif WHICH == "player" then
  mk("playerdata/characters/fake"); put("playerdata/characters/fake/character.lua", "return {"); put("playerdata/affects.lua", "return {")
  local bad = 'return { [1] = {'; put("playerdata/characters/fake/eqsets.lua", bad)
  local p = require("modules.core.player")
  ok(p.get("home") == nil, "get: nil"); R.words(); p.get("eqbag", "[eq]"); ok(R.words():find("character.lua: ", 1, true), "get names the broken file")
  local a, e = pcall(require, "modules.affects.process"); ok(not a and tostring(e):find("affects.lua", 1, true), "affects refuse")
  require("modules.eq")
  for _, c in ipairs{ "eqsave", "eqwear", "eqcheck", "eqsets" } do type_(c, c == "eqsets" and "del 1" or "1"); ok(R.words():find("RED", 1, true) and #R.sent == 0, c .. " refuses") end
  ok(get("playerdata/characters/fake/eqsets.lua") == bad, "eqsets unchanged")
  R.words(); R.pass(4); local w = R.words(); ok(select(2, w:gsub("RED", "")) >= 3, "said after 3 s")
  fresh("modules.core.player", "modules.eq", "modules.affects.process"); os.remove(P .. "playerdata/affects.lua"); os.remove(P .. "playerdata/characters/fake/eqsets.lua")
  a, e = pcall(require, "modules.affects.process"); ok(a, "affects missing: loads " .. tostring(e))
  require("modules.eq"); type_("eqsave", "5"); ok((get("playerdata/characters/fake/eqsets.lua") or ""):find("hat", 1, true), "eqsets missing: eqsave writes")
elseif WHICH == "save" then   -- a big map, loaded and saved, is the same file
  mk("moduledata/map"); local f = "moduledata/map/aard.map"; dofile(T .. "/fake_map.lua")(P .. f, 35000)
  local a = get(f); local M = require("modules.map.store"); ok(M.count == 35000, "rooms loaded: " .. tostring(M.count))
  ok(M.save() and get(f) == a, "saved map is byte for byte the same")
elseif WHICH == "lines" then
  mk("clientdata/alias"); mk("clientdata/act")
  put("clientdata/alias/aliases.txt", "su = clash\ngq = get all\nnonsense line\n"); R.al.su = function() end
  local al = require("client.alias"); al.load(); type_("/alias", "zz = look"); local s = get("clientdata/alias/aliases.txt")
  ok(s:find("su = clash", 1, true) and s:find("nonsense line", 1, true) and s:find("gq = get all", 1, true) and s:find("zz = look", 1, true), "alias lines kept")
  type_("/unalias", "gq"); s = get("clientdata/alias/aliases.txt"); ok(not s:find("gq", 1, true) and s:find("su = clash", 1, true), "unalias removes only its own")
  local ts = rune.trigger.regex; rune.trigger.regex = function(p) if p:find("(", 1, true) then error("bad regex") end return h() end
  put("clientdata/act/acts.txt", "/ab(/ = no\nhungry = eat\n"); require("client.act"); type_("/act", "thirsty = drink"); s = get("clientdata/act/acts.txt")
  ok(s:find("/ab(/ = no", 1, true) and s:find("hungry = eat", 1, true) and s:find("thirsty", 1, true), "act lines kept")
elseif WHICH == "writes" then   -- every module's save, onto a disk that's full from the start
  local util = require("client.util"); local open, rename = io.open, os.rename; local files, n_full = {}, 0
  -- a file that takes `room` bytes, then the disk is full. late: only the flush at the end says so; else only
  -- one write does and there's room again after it, so a save that ignores that write would look fine
  local function full(room, late)
    io.open = function(path, mode)
      if not (mode or "r"):find("[wa]") then return open(path, mode) end
      files[#files + 1] = path; local left, failed = room, false
      return { write = function(_, ...) for _, x in ipairs{ ... } do left = left - #tostring(x) end
                 if left < 0 and not late and not failed then failed = true; n_full = n_full + 1; return nil, "No space left on device", 28 end return true end,
               flush = function() if left < 0 and late then return nil, "No space left on device", 28 end return true end, close = function() return true end }
    end
    os.rename = function(...) ok(false, "renamed a cut-off file over " .. tostring(select(2, ...))); return true end
  end
  local function back() io.open, os.rename = open, rename end
  local function try(what, fn)
    for _, late in ipairs{ false, true } do for _, room in ipairs{ 0, 40 } do
      files = {}; R.words(); full(room, late); local good, r = pcall(fn); back()
      ok(good and #files > 0, what .. ": tried to save " .. tostring(r)); ok(R.words():find("No space left", 1, true), what .. ": says why (" .. room .. " bytes, " .. (late and "at the end" or "at the write") .. ")")
    end end
  end
  for _, d in ipairs{ "moduledata/map", "moduledata/pnotes", "moduledata/inviter", "moduledata/spup", "areas/soh", "clientdata/alias", "clientdata/act", "playerdata/characters/fake" } do mk(d) end
  put("moduledata/map/aard.map", "R\t1\tz\tt\t\t\tOne\nR\t2\tz\tt\t\t\tTwo\nX\t1\t2\tn\t\t\nX\t2\t1\ts\t\t\n"
    .. "R\t3\tz\tt\t\t\tThree\nR\t4\tz\tt\t\t\tFour\nR\t5\tz\tt\t\t\tFive\n")
  local M = require("modules.map"); M.here = 1; M.dirty = true
  try("map", function() assert(M.save() == false and M.dirty) end)
  local nth = 0; try("labels", function() nth = nth + 1; M.label("cavewithaverylongname" .. nth) end)
  require("modules.pnotes"); try("pnotes", function() R.al.pnote("bob a note that is long enough") end)
  require("modules.inviter"); try("inviter", function() nth = nth + 1; R.al.inviter("trusted add bobby" .. string.char(96 + nth)) end)
  local real = package.loaded["modules.core.player"]; spup_stubs()
  require("modules.spup"); try("spup", function() nth = nth + 1; R.al.spup("blacklist add bobby" .. string.char(96 + nth)) end)
  package.loaded["modules.core.player"] = real
  require("areas.soh"); try("soh", function() R.al.soh("bob key") end)
  R.al.su = nil; require("client.alias"); try("alias", function() nth = nth + 1; R.al["/alias"]("zz" .. nth .. " = look at something that is long") end)
  require("client.act"); try("act", function() nth = nth + 1; R.al["/act"]("thirsty" .. nth .. " = drink something that is long") end)
  require("modules.core.player"); require("modules.eq"); try("eqsave", function() R.al.eqsave("5") end)
  -- the log of names the game spells differently: what isn't applied yet is written back
  put("moduledata/map/mapnames.log", "2026-01-01 10:00\t1\tz\tOne\tUno\n2026-01-01 10:00\t2\tz\tTwo\tDos\n2026-01-01 10:00\t3\tz\tThree\tTres\n"
    .. "2026-01-01 10:00\t4\tz\tFour\tCuatro\n2026-01-01 10:00\t5\tz\tFive\tCinco, a longer name than it was\n")
  nth = 0; try("map renames", function() nth = nth + 1; M.renames("apply " .. nth) end)
  os.execute("mkdir -p '" .. CFG .. "/state'"); rune.history = { add = function() end, get = function() return { "look", "say a line that is long enough to fill the disk" } end }
  local history = require("client.history"); history.size(10)
  for _, h in ipairs(R.hk) do if h.p == "input" then h.fn("look", {}) end end
  try("history", function() R.fire(R.hk, "disconnected") end)
  ok(n_full > 0, "the full disk was hit")
  -- with room again, each one saves
  ok(M.save(), "map saves"); M.label("cave"); M.renames("apply 5"); R.al.pnote("bob another note"); R.al.inviter("trusted add carol"); R.al.soh("ann key")
  R.al["/alias"]("zy = look"); R.al["/act"]("hungry = eat"); R.al.eqsave("6"); R.fire(R.hk, "disconnected")
  for f, has in pairs{ ["moduledata/map/aard.map"] = "R\t5\t", ["moduledata/map/labels.lua"] = "cave", ["moduledata/pnotes/pnotes.lua"] = "another note", ["moduledata/inviter/lists.lua"] = "carol",
    ["areas/soh/keywords.lua"] = "ann", ["clientdata/alias/aliases.txt"] = "zy = look", ["clientdata/act/acts.txt"] = "hungry = eat", ["playerdata/characters/fake/eqsets.lua"] = "hat", ["../state/history.log"] = "look" } do
    ok((get(f) or ""):find(has, 1, true), f .. " saved")
  end
elseif WHICH == "full" then   -- CFG is on a full disk: old small file there
  local util = require("client.util"); os.execute("mkdir -p '" .. P .. "'")
  put("a.txt", "OLD"); local room = io.open(CFG .. "/filler", "w"); room:setvbuf("full", 65536)
  while room:write(("x"):rep(65536)) and room:flush() do end; room:close()
  R.words(); local r = util.write_file(P .. "a.txt", function(fh)
    for i = 1, 20000 do local wrote, why = fh:write("line ", i, " xxxxxxxxxxxxxxxxxxxx\n"); if not wrote then return nil, why end end
    return true
  end, "[t]")
  local w = R.words(); print("  said: " .. w)
  ok(r == false, "full disk: returns false"); ok(get("a.txt") == "OLD", "full disk: old file kept"); ok(w:find("RED", 1, true) and w:find("a.txt", 1, true), "full disk: said")
  ok(io.open(P .. "a.txt.tmp") == nil, "tmp removed")
  r = util.append_file(P .. "a.log", ("y"):rep(300000), "[t]"); ok(r == false, "full disk: append says so")
  os.remove(CFG .. "/filler"); ok(util.write_file(P .. "a.txt", function(fh) return fh:write("NEW") end, "[t]") and get("a.txt") == "NEW", "space again: saves")
end
print(("%s: %d checks, %d failed"):format(WHICH, n, fails))
os.exit(fails == 0 and 0 or 1)
