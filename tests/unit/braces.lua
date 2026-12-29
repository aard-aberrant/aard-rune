-- { } and #N, through a copy of Rune's splitter (lua/core/input.lua)
-- scenarios: typed defer files
T, ROOT = arg[1], arg[2]; local WHICH, TMP = arg[3], arg[4]
package.path = ROOT .. "/?.lua;" .. ROOT .. "/?/init.lua"
local fails, n = 0, 0
local function ok(c, m) n = n + 1; if not c then fails = fails + 1; print("  FAIL " .. m) end end
local R = dofile(T .. "/game.lua")({ rooms = {}, dir = TMP })

-- Rune's: ; splits, ;; is a literal ;, then #N, then aliases
function rune.send(text)
  local from, i = 1, 1
  local function one(src)
    local cmd = src:gsub(";;", ";"):gsub("^%s+", ""):gsub("%s+$", "")
    local times = src:match("^%s*#(%d+)%s+%S")
    if times then cmd = cmd:match("^#%d+%s+(.*)$") end
    for _ = 1, tonumber(times) or 1 do
      local word, args = cmd:match("^(%S+)%s*(.*)$")
      if word and R.al[word] then
        local more = R.al[word](args)
        if more then rune.send(more) end
      else rune.send_raw(cmd) end
    end
  end
  while true do
    local at = text:find(";", i, true)
    if not at then one(text:sub(from)); return end
    if text:sub(at + 1, at + 1) == ";" then i = at + 2
    else one(text:sub(from, at - 1)); from, i = at + 1, at + 1 end
  end
end
local function typed(line)
  R.took(); R.words()
  local mine = false
  for _, h in ipairs(R.hk) do if h.p == "input" and h.fn(line, { mode = "command" }) == false then mine = true end end
  if not mine then rune.send(line) end
  return R.took()
end
local function is(line, want) local s = typed(line); ok(s == want, line .. "\n    want " .. want .. "\n    got  " .. s) end
local function refused(line, why) local s = typed(line); local w = R.words(); ok(s == "" and w:find(why, 1, true), line .. " refused: " .. s .. " / " .. w) end

if WHICH == "typed" then
  require("client.alias.braces")
  R.al.arg = function(a) rune.send_raw("<" .. a .. ">") end
  -- as before braces worked anywhere
  is("#3 kill orc; get all", "kill orc|kill orc|kill orc|get all")
  is("#2 {kill orc; get all}", "kill orc|get all|kill orc|get all")
  is("#2 kill #.orc; get all", "kill 1.orc|kill 2.orc|get all")
  is("#2 {kill #.orc; get all}", "kill 1.orc|get all|kill 2.orc|get all")
  is("say a;;b; look", "say a;b|look")
  -- anywhere in a line, nested
  is("look; #2 {kill #.orc; get all cor}; sac all", "look|kill 1.orc|get all cor|kill 2.orc|get all cor|sac all")
  is("#2 {#3 say hi}", "say hi|say hi|say hi|say hi|say hi|say hi")
  is("#2 {look #; #2 {kill #.orc; x}; bye #}", "look 1|kill 1.orc|x|kill 2.orc|x|bye 1|look 2|kill 1.orc|x|kill 2.orc|x|bye 2")
  is("#2 #2 say #", "say 1|say 2|say 1|say 2")
  is("arg {open u; u}; look", "<{open u; u}>|look")
  is("#2 {a; b}; say x;;y", "a|b|a|b|say x;y")
  is("say :{", "say :{"); is("say :}; look", "say :}|look")
  -- all or nothing
  refused("look; #2 {a; b", "no closing }"); refused("look; arg {a; b", "no closing }")
  refused("#2 {a; b} c; d", "missing after the }"); refused("#2 {}", "nothing in the { }")
  refused("#101 {a}", "N from 1 to 100"); refused("#100 {#100 {a; b}}", "over 1000")
elseif WHICH == "defer" then
  require("modules.defer"); require("modules.spellup")
  local function state(s) R.gmcp("char.status", { state = s, level = 50 }) end
  -- The game: answers each {defer n} echo in turn. react(cmd): what it does at a command
  local function play(react)
    local all = {}
    while true do
      local s = R.took(); if s == "" then return table.concat(all, "|") end
      for c in (s .. "|"):gmatch("([^|]*)|") do
        local m = c:match("^echo ({defer %d+})$")
        if m then ok(R.line(m) and R.line("") and not R.line("text"), "marker and its blank line hidden") else all[#all + 1] = c; if react then react(c) end end
      end
    end
  end
  local function after(line, now, later)
    state(8); is(line, now); state(3); local s = play(); ok(s == later, line .. " after: " .. s)
    ok(R.al.dq() == nil and R.words():find("nothing held", 1, true), line .. " done: nothing held")
  end
  local AA = "autoassist off; defer {c armor; c bless; autoassist on}"
  after(AA .. "; look", "autoassist off|look", "c armor|c bless|autoassist on")
  after("defer a; b", "b", "a")
  after("defer {a; b}; defer {a;b}; defer c", "", "a|b|c")
  after("defer {c armor; #2 {kill #.orc; x}}", "", "c armor|kill 1.orc|x|kill 2.orc|x")
  after("defer {a; b}; defer c; defer clear", "", "")
  after("defer a; defer b; defer {c; d}; defer pop", "", "a|b")
  after("defer a; defer pop; defer pop; defer b", "", "b")
  after("defer {pop}", "", "pop")
  after("defer say x;;y", "", "say x;y")
  after("defer -once {a; b}; defer c", "", "a|b|c")
  after("defer {a", "", "")
  state(8); typed("defer a; defer {b; c}"); typed("dq"); local w = R.words()
  ok(w:find("1. a\n", 1, true) and w:find("2. {b; c}", 1, true), "dq lists: " .. w)
  typed("defer queue"); ok(R.words():find("2. {b; c}", 1, true), "defer queue is dq"); state(3); play()
  -- refused: the whole of it stays, and no autoassist on
  state(8); typed(AA .. "; defer z"); state(3)
  local function refuse(c) if c == "c bless" then state(8); R.line("You can't concentrate enough to cast 'bless'.") end end
  local s = play(refuse); ok(s == "c armor|c bless", "refused: stops there: " .. s)
  R.words(); typed("dq"); w = R.words(); ok(w:find("1. {c armor; c bless; autoassist on}", 1, true) and w:find("2. z", 1, true), "refused: held whole: " .. w)
  state(3); s = play(); ok(s == "c armor|c bless|autoassist on|z", "again after the next fight: " .. s)
  -- a fight starts first
  state(8); typed("defer {a; b}"); state(3); s = play(function(c) if c == "a" then state(8) end end); ok(s == "a", "a fight starts: stops: " .. s)
  state(3); s = play(); ok(s == "a|b", "all of it again: " .. s)
  -- refused before GMCP says so, or not for a fight: the next fight's end, not over and over
  state(8); typed("defer a"); state(3); s = play(function() R.line("Not while you are fighting!") end); ok(s == "a", "refused once: " .. s)
  state(3); state(3); ok(R.took() == "", "not again out of a fight"); state(8); ok(R.took() == "", "nor in one")
  state(3); s = play(); ok(s == "a", "after it: " .. s)
  -- -once
  state(8); typed("defer -once c bless"); state(3); play(refuse); state(3); s = play(); ok(s == "", "-once: not again: " .. s)
  -- no answer; popped, or a disconnect, while being sent
  state(8); typed("defer {a; b}"); state(3); R.took(); R.words(); R.pass(31); ok(R.took() == "" and R.words():find("no answer", 1, true), "no answer: stops")
  state(8); state(3); s = play(); ok(s == "a|b", "no answer: again after a fight: " .. s)
  state(8); typed("defer {a; b}"); typed("defer c"); state(3); R.took(); typed("defer pop"); typed("defer pop"); state(3); ok(R.took() == "", "popped: the rest isn't sent"); R.pass(200)
  state(8); typed("defer {a; b}"); state(3); R.took(); R.words(); R.fire(R.hk, "disconnected"); ok(R.words():find("dropped: {a; b}", 1, true), "disconnect says"); state(8); state(3); ok(R.took() == "", "disconnect: gone")
  -- out of a fight: only sent - all at once, each time, nothing watched or held
  for _ = 1, 3 do rune.send("defer c heal") end
  s = R.took(); ok(s == "c heal|c heal|c heal", "out of a fight, typed 3 times: " .. s)
  R.al.defer("{a; b}"); s = R.took(); ok(s == "a|b", "braces out of a fight: " .. s)
  R.line("Not while you are fighting!"); state(8); state(3); ok(R.took() == "", "out of a fight: never again")
  -- su: autoassist as it was
  package.loaded["modules.core.player"].get = function() return "spellup luck %0;spellup %0" end
  package.loaded["modules.core.player"].fill = function(t) return t end
  local function su(was, now, later)
    state(8); typed("su"); ok(R.took() == "", "su: asks first"); R.gmcp("config", { autoassist = was }); s = R.took(); ok(s == now, "su " .. was .. " now: " .. s)
    typed("su"); ok(R.took() == "", "su again: nothing new")
    if was == "NO" then R.gmcp("config", { autoassist = "NO" }) end
    state(3); s = play(); ok(s == later, "su " .. was .. " after: " .. s)
  end
  R.al.su(""); R.gmcp("config", { autoassist = "YES" }); s = R.took()
  ok(s == "autoassist off|spellup luck|spellup|autoassist on", "su out of a fight: all at once: " .. s)
  su("YES", "autoassist off", "spellup luck|spellup|autoassist on"); su("NO", "", "spellup luck|spellup")
elseif WHICH == "files" then   -- /alias and /act commands, and grep
  os.execute("mkdir -p '" .. TMP .. "/private/clientdata/alias' '" .. TMP .. "/private/clientdata/act'")
  require("client.alias"); require("client.act"); require("modules.grep")
  R.al["/alias"]("t = look; #2 {kill #.%1; get all}")
  is("t orc; bye", "look|kill 1.orc|get all|kill 2.orc|get all|bye")
  R.al["/alias"]("bad = #2 {a; b"); ok(not R.al.bad, "/alias: no closing } refused")
  R.al["/act"]("hungry = #2 {eat #; drink}")
  local t = R.trigs[#R.trigs]; R.took(); rune.send(t.fn); local s = R.took(); ok(s == "eat 1|drink|eat 2|drink", "/act: " .. s)
  is("grep x {eq; inv}; look", "echo {grep}|eq|inv|echo {/grep}|look")
end
print(WHICH .. ": " .. n .. " checks, " .. fails .. " failed"); os.exit(fails == 0 and 0 or 1)
