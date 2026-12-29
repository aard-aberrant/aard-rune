-- Replies hidden from you, typed ones shown, and what a disconnect clears
-- scenarios: cp affects moons where target defer
T, ROOT = arg[1], arg[2]; local WHICH, TMP = arg[3], arg[4]
package.path = ROOT .. "/?.lua;" .. ROOT .. "/?/init.lua"
local fails, n = 0, 0
local function ok(c, m) n = n + 1; if not c then fails = fails + 1; print("  FAIL " .. m) end end
local rooms = { [1] = { name = "Room A", area = "za", exits = {}, flags = "", data = "", note = "", terrain = "" } }
local H = { rooms = rooms }
local R = dofile(T .. "/game.lua")(H)
local pl, auto, game = package.preload, H.auto, H.game
local shown, count, login, drop, room = H.shown, H.count, H.login, H.drop, H.room

if WHICH == "cp" then
  pl["modules.target"] = function() return auto{ get = function() end } end
  require("modules.cpquest.campaign"); login(); room(); R.took()
  local CP = { "You still have to kill a rat (Area A)", "Note: Dead means whatever", "You have 1 days, 2 hours and 3 minutes left to finish this campaign." }
  local function typed() R.al.cp("check") end
  local function hidden() R.took(); R.line("Congratulations, that was one of your CAMPAIGN mobs!"); ok(count(table.concat(R.sent, "|"), "cp check") == 1, "a hidden cp check goes") end
  ok(shown(unpack(CP)) == 0, "login check hides"); R.pass(5)
  typed(); ok(shown(unpack(CP)) == 3, "typed shows")
  hidden(); ok(count(R.took(), "cp check") >= 1 and shown(unpack(CP)) == 0, "hidden hides")
  R.pass(200); hidden(); typed(); ok(shown(unpack(CP)) == 0, "hidden first of two"); R.pass(5); ok(shown(unpack(CP)) == 3, "typed second of two")
  R.pass(200); hidden(); drop(); R.pass(200); login(); ok(shown(unpack(CP)) == 0, "reconnect: login check hides"); R.pass(5); typed(); ok(shown(unpack(CP)) == 3, "reply due at a disconnect: next typed one shows")
  R.pass(200); hidden(); shown(CP[1]); drop(); R.pass(5); login(); shown(unpack(CP)); R.pass(5); typed(); ok(shown(unpack(CP)) == 3, "cut off half way: next typed one shows")
  R.pass(200); hidden(); ok(shown("You are not currently on a campaign.") == 0, "none: hidden"); R.pass(5); typed(); ok(shown("You are not currently on a campaign.") == 1, "none: typed shows")
elseif WHICH == "affects" then
  require("modules.affects"); login(); room()
  local s = R.took(); ok(count(s, "slist affected") == 1 and count(s, "totem") == 1, "login: one slist, one totem: " .. s)
  local SL = { "{spellheaders affected}", "155,aid,2,221,100,-1,1", "{/spellheaders}", "{recoveries affected}", "{/recoveries}" }
  local function run() R.said = {}; for _, l in ipairs(SL) do R.line(l) end return #R.said end
  ok(run() == 0, "hidden slist hides"); ok(shown("You don't currently have a totem.") == 0, "hidden totem hides")
  R.al.slist("affected"); ok(run() == 5, "typed slist shows"); R.al.totem(); ok(shown("You don't currently have a totem.") == 1, "typed totem shows")
  R.al.affectsreset(); R.al.slist("affected"); ok(run() == 0 and run() == 5, "both together")
  R.gmcp("char.base", { name = "Fake", subclass = "Shaman" }); R.took()
  R.al.affectsreset(); R.al.totem(); R.took(); drop(); login(); s = R.took()
  ok(count(s, "slist affected") == 1 and count(s, "totem") == 1, "reconnect: refreshed: " .. s)
  ok(run() == 0, "reconnect: login's slist hides"); ok(shown("You don't currently have a totem.") == 0, "reconnect: login's totem hides")
  R.al.slist("affected"); ok(run() == 5, "reconnect: typed slist shows"); R.al.totem(); ok(shown("You don't currently have a totem.") == 1, "reconnect: typed totem shows")
  R.took(); drop(); login("Barbarian"); ok(count(R.took(), "totem") == 0, "no totem query off a Shaman")
elseif WHICH == "moons" then
  require("modules.moons"); login(); R.took()
  local W = { "The temperature is warm.", "wind", "sky", "", "The white moon is standing in the sky.", "" }
  local short = { W[1], W[2], "", W[5], "" }
  ok(shown(unpack(short)) == 0, "login's weather hides"); R.al.weather(""); ok(shown(unpack(short)) == 5, "typed shows")
  R.pass(60); game.room.num = 99; drop(); login(); R.took(); drop(); login(); R.took()
  ok(shown(unpack(short)) == 0, "reconnect twice: login's hides"); R.pass(5); R.al.weather(""); ok(shown(unpack(short)) == 5, "reconnect: typed shows")
elseif WHICH == "where" then
  local W = require("modules.core.where"); local ask, busy, probe = W.ask, W.busy, W.probe
  login(); R.took(); local a, b
  local function ans(mob, rm) return shown("{where}", ("%-30s%s"):format(mob, rm), "{/where}", "") end
  ask("rat", function(...) a = { ... } end); ok(busy() and R.took() == "where rat", "asks")
  ok(ans("a rat", "Room A") == 0 and a and a[1] == "a rat" and a[2] == "Room A" and not busy(), "answer hidden and read")
  a = nil; ask("rat", function(...) a = { ... } end); ok(shown("{where}There is no rat around here.{/where}") == 0 and a[1] == nil and a[2]:find("no rat"), "one-line answer")
  a = nil; probe("a big rat", function(...) a = { ... } end); R.took(); ans("a rat", "R1"); ok(R.took():find("2.", 1, true), "probe asks the next one"); ans("a big rat", "R2"); ok(a and a[2] == "R2", "probe finds it")
  -- two at once
  a, b = nil, nil; ask("rat", function(...) a = { ... } end); ask("cat", function(...) b = { ... } end)
  ans("a rat", "RA"); ans("a cat", "RC"); ok(a and a[1] == "a rat" and b and b[1] == "a cat", "two at once: each gets its own")
  -- typed with one out
  a = nil; if R.al.where then R.al.where("dog") else rune.send_raw("where dog") end; ask("rat", function(...) a = { ... } end)
  ok(ans("a dog", "RD") >= 1, "typed shows"); ok(ans("a rat", "RA") == 0 and a and a[1] == "a rat", "hidden after a typed one")
  -- disconnect
  a = nil; ask("rat", function(...) a = { ... } end); R.took(); drop(); ok(a and a[3] and not busy(), "disconnect: cb told, not busy")
  local calls = 0; probe("a big rat", function() calls = calls + 1 end); R.took(); drop(); ok(calls == 1 and R.took() == "", "disconnect: probe ends, sends nothing")
  login(); if R.al.where then R.al.where("dog") end; ok(ans("a dog", "RD") >= 1, "disconnect: next typed shows")
  -- no reply at all
  a, b = nil, nil; ask("rat", function(...) a = { ... } end); R.pass(61); ok(not busy(), "no reply in 60 s: not busy"); ask("cat", function(...) b = { ... } end); ans("a cat", "RC"); ok(b and b[1] == "a cat", "next one gets its own answer")
elseif WHICH == "target" then
  local tg = require("modules.target"); require("modules.hunt"); login(); room(); R.took()
  local function ans(mob, rm) shown("{where}", ("%-30s%s"):format(mob, rm), "{/where}", "") end
  tg.set({ name = "a big rat", zone = "za", src = "quest" }); R.pass(0.1); local s = R.took(); ok(s:find("^where "), "target check asks: " .. s)
  R.al.hunt(""); R.took()   -- same name: hunt probes too
  ans("a big rat", "Room A"); ans("a big rat", "Room A"); s = R.took(); ok(s:find("hunt ", 1, true), "target and hunt together: hunt goes: " .. s)
  ok(tg.get().room == "Room A", "target together: room found")
  tg.set({ name = "a big rat", zone = "za", src = "quest" }); R.pass(0.1); R.took(); R.words(); drop(); ok(not R.words():find("can't find"), "disconnect: no false 'can't find'")
  R.pass(3); ok(R.took() == "", "disconnect: nothing sent meanwhile"); login(); R.took(); room(); R.pass(2); ok(R.took():find("where ", 1, true), "after the login: checked again")
elseif WHICH == "defer" then
  require("modules.queueheal"); require("modules.spellup"); require("modules.defer"); require("modules.hunt"); login(); R.took()
  local gs = {}; rune.gmcp.send = function(s) gs[#gs + 1] = s end
  local function fight() R.gmcp("char.status", { state = 8, level = 50 }) end
  local function typed_defer(s) R.al.defer(s:match("^defer%s*(.*)$")) end   -- as Rune hands it over
  local h = R.al.h; R.al.h = function(a) R.al.defer(h(a):match("^defer (.*)$")) end   -- Rune runs what it returns
  fight(); R.al.h("bob"); typed_defer("defer {say hi; wave}"); typed_defer("defer {say hi;wave}"); ok(R.took() == "", "held in a fight")
  local function answer()   -- the game answers each hidden echo
    local all = {}
    while true do
      local s = R.took(); if s == "" then return table.concat(all, "|") end
      for c in (s .. "|"):gmatch("([^|]*)|") do local m = c:match("^echo ({defer %d+})$"); if m then R.line(m) else all[#all + 1] = c end end
    end
  end
  R.gmcp("char.status", { state = 3 }); local s = answer(); ok(s == "cast 'incomplete healing' bob|say hi|wave", "sent after the fight, once: " .. s)
  fight(); R.al.h(""); typed_defer("defer say hi"); R.al.su(""); R.al.autohunt("rat"); R.took(); R.words(); drop()
  local w = R.words(); ok(w:find("say hi", 1, true) and w:find("cast 'incomplete", 1, true) and w:find("[su]", 1, true) and w:find("autohunt", 1, true), "says what it dropped: " .. w)
  R.gmcp("char.status", { state = 1 }); ok(R.took() == "", "nothing sent at the login prompts")
  login(); R.took(); R.words(); typed_defer("defer"); ok(R.words():find("nothing held", 1, true), "defer list empty")
  R.al.su(""); R.gmcp("config", { autoassist = "NO" }); ok(R.took():find("spellup", 1, true), "su works at once after")
  R.al.defer("clear"); R.took(); R.line("Not while you are fighting!"); R.gmcp("char.status", { state = 3 }); ok(R.took() == "", "autohunt is off")
  R.al.h(""); ok(R.took():find("cast", 1, true), "h works after")
end
print(("%s: %d checks, %d failed"):format(WHICH, n, fails))
os.exit(fails == 0 and 0 or 1)
