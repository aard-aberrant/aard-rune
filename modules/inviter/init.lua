-- inviter (require("modules.inviter")): group invites by request, and group
-- commands members send through gtell - while you lead. On at Rune's start;
-- inviter off leaves every tell and gtell alone (INV on the group title
-- while on: widgets/inv.lua).
--
-- Tell: someone tells you the passphrase (default "invite", the whole tell):
--   you lead             -> group invite <them> (not if they're blacklisted)
--   grouped, not leading -> a tell back naming the leader
--   not grouped          -> nothing
-- Gtell (you lead): "gt <command> ..." from any member, yours included (so
-- a kick of yours is seen by the group):
--   invite <name>   cancel <name>   flag public|private
--   leader <name|me>   rename <text>   kick <name>   ihelp [command]
-- Each command has a level: all (any member), trusted (names on your
-- trusted list; you always are), leader (you only). ihelp is always all.
-- Blacklisted names can use nothing and are never invited. A rename keeps
-- the member's colors.
-- An invite the module sent that fails is reported to whoever asked: by
-- gtell for gt invite (every reason); by tell for a passphrase - in
-- another group, already invited, or (by reply, if they're still the last
-- to tell you) when you can't see them. A failed rename or leader change
-- goes to gtell.
-- While you fight (state 8) every request waits for the fight's end
-- (game.defer).
--
-- Commands:
--   inviter [on|off]                          on or off; alone: the status
--   inviter trusted|blacklist [add|remove <name>]
--     the lists (alone: shown); a name added to one leaves the other
-- The lists are private/moduledata/inviter/lists.lua (every character's),
-- read at load and written at each change - the folder is yours to make;
-- without it, or with a broken file, inviter doesn't load.
-- Settings, your character's inviter section
-- (private/playerdata/characters/<name>/character.lua), all optional,
-- read at load (/reload after an edit):
--   inviter = {
--     phrase = "invite",
--     prefix = "[Inviter] ",          -- starts each message sent for you; @-codes ok
--     levels = { kick = "trusted" },  -- only the ones to change
--   }
--
-- Untrusted input (anything another player typed) is escaped before it is
-- sent: names are cut to letters; rename text has control characters and
-- semicolons taken out (its color codes stay). Everything goes out with
-- rune.send_raw, not rune.send, which would split text at ";" and run your
-- aliases on it. Every message the module sends starts with the prefix, and
-- your own gtells starting with it are skipped: a notice is never read as
-- a command.
--
-- The group commands (group invite/cancel/flag/leader/rename/kick) and the
-- refusal lines are Hadar's Group Manager's (MUSHclient); seen here live:
-- "You invite Blunt to join group: testing." and the tell/gtell forms.
--
-- Cost: one GMCP comm.channel handler. Per channel message: the on check
-- and a compare on the channel. A gtell while you don't lead: one view
-- read and a compare. A tell: its colors stripped and one pattern (the
-- last to tell you is kept, for reply). No standing triggers: after an
-- invite or rename the module sent, a few plain starts triggers until the
-- game's answer (10 s at most).

local util = require("client.util")
local colors = require("client.ui.colors")
local view = require("client.ui.view")
local theme = require("client.ui.theme")
local game = require("modules.core.game")       -- name, defer
local player = require("modules.core.player")   -- the inviter section
require("modules.group")   -- publishes group.leader and group.members, read here

local say, warn, trim = util.say, util.warn, util.trim

local LEVELS = {   -- Hadar's defaults, flag and rename raised to trusted
  invite = "all", cancel = "all", flag = "trusted",
  leader = "trusted", rename = "trusted", kick = "leader",
}
local HELP = {
  invite = "invite <name> - invite someone to the group",
  cancel = "cancel <name> - take back an invite not yet accepted",
  flag   = "flag <public|private> - make the group public or private",
  leader = "leader <name|me> - make someone the group's leader",
  rename = "rename <text> - rename the group (colors ok)",
  kick   = "kick <name> - remove someone from the group",
  ihelp  = "ihelp [command] - these commands and who may use them",
}
local ORDER = { "invite", "cancel", "flag", "leader", "rename", "kick" }
local WATCH_SECS = 10   -- the most a reply is waited for
local DEFAULT_PREFIX = "[Inviter] "

local dbg = require("client.debug").topic("inviter", "tells and gtells the inviter module acts on or skips, and why")

-- Settings: read at each use (player keeps the file read at load)
local function conf()
  local s = player.get("inviter")
  return type(s) == "table" and s or {}
end
local function level(c, cmd)
  local l = type(c.levels) == "table" and c.levels[cmd]
  if l == "all" or l == "trusted" or l == "leader" then return l end
  return LEVELS[cmd]
end
local function phrase(c) return type(c.phrase) == "string" and c.phrase ~= "" and c.phrase or "invite" end
local function prefix(c) return type(c.prefix) == "string" and c.prefix ~= "" and c.prefix or DEFAULT_PREFIX end

-- A name as the game takes it: letters only, lowercased; nil if none
local function clean_name(s)
  local n = s and s:match("^%a+$")
  return n and n:lower() or nil
end
local function cap(name) return name:sub(1, 1):upper() .. name:sub(2) end
-- Text safe to send: one line (control characters out)
local function line(s) return (s:gsub("%c", "")) end
-- Another player's text: one line, and no ";" (a command separator to
-- Rune's rune.send and to many clients)
local function esc(s) return (line(s):gsub(";", "")) end
local function send(s) rune.send_raw(line(s)) end
-- A message for the group or one player, the prefix first
local function gt(msg) send("gtell " .. prefix(conf()) .. msg) end
local function tell(name, msg) send("tell " .. name .. " " .. prefix(conf()) .. msg) end

-- The lists: sets (name -> true), from private/moduledata/inviter/lists.lua
local DIR = util.moduledata("inviter")
local FILE = DIR .. "/lists.lua"
local lists = { trusted = {}, blacklist = {} }
do
  local t = util.own_data(FILE, "[inviter]", { "inviter" })
  for kind, set in pairs(lists) do
    for _, n in ipairs(type(t[kind]) == "table" and t[kind] or {}) do
      local name = type(n) == "string" and clean_name(n)
      if name then set[name] = true end
    end
  end
end
local function sorted(set)
  local out = {}
  for n in pairs(set) do out[#out + 1] = n end
  table.sort(out)
  return out
end
local function save()
  if not util.dir_exists(DIR) then
    warn("[inviter] not saved: make the folder " .. DIR .. " first.")
    return false
  end
  return util.write_file(FILE, function(fh)
    local ok, err = fh:write("-- inviter's lists (inviter trusted|blacklist add|remove <name>)\nreturn {\n")
    for _, kind in ipairs({ "trusted", "blacklist" }) do
      local names = sorted(lists[kind])
      for i, n in ipairs(names) do names[i] = string.format("%q", n) end
      if ok then ok, err = fh:write("  " .. kind .. " = { " .. table.concat(names, ", ") .. " },\n") end
    end
    if ok then ok, err = fh:write("}\n") end
    return ok, err
  end, "[inviter]")
end

-- Requests run in order; while fighting, held for the fight's end
local queue = {}
local function flush()
  local q = queue
  queue = {}
  for _, fn in ipairs(q) do fn() end
end
local function later(fn)
  queue[#queue + 1] = fn
  game.defer("inviter", flush, false, function()
    say("[inviter] disconnected - " .. #queue .. " held request" .. (#queue == 1 and "" or "s") .. " dropped.")
    queue = {}
  end)
end

-- The leader as the game spells it (group.leader is lowercased)
local function leader_shown(l)
  for _, m in ipairs(view.get("group.members") or {}) do
    if m.leader then return m.name end
  end
  return l
end
local function leading() return view.get("group.leader") == game.name end

-- The last player to tell you something: reply goes to them
local last_teller

-- The game's answer to an invite or rename the module just sent: plain
-- starts triggers, all removed at the first answer (or after WATCH_SECS).
-- spec: { { kind, text, fn(clean) -> true when it was the answer }, ... }
local seq = 0
local function watch(spec)
  seq = seq + 1
  local handles, timer = {}, nil
  local function done()
    for _, h in ipairs(handles) do h:remove() end
    handles = {}
    if timer then timer:cancel(); timer = nil end
  end
  for i, s in ipairs(spec) do
    handles[#handles + 1] = rune.trigger[s[1]](s[2], function(_, ctx)
      if s[3](ctx.line:clean()) then done() end
    end, { name = "inviter_watch" .. seq .. "_" .. i })
  end
  timer = rune.timer.after(WATCH_SECS, done)
end

-- After group invite <name>: report(reason, kind) for a refusal
local NAME_LED = {   -- after the name
  { " is a member of another group.", "is in another group", "other" },
  { " has already been invited into this group.", "already has an invite waiting", "invited" },
  { " is already a member of this group.", "is already in the group", "member" },
  { " does not want to talk to you!", "is not a player", "npc" },
}
local function watch_invite(name, report)
  local N = cap(name)
  watch({
    { "starts", "You invite " .. N .. " to join group: ", function() return true end },
    { "starts", N .. " ", function(clean)
        for _, r in ipairs(NAME_LED) do
          if clean == N .. r[1] then report(N .. " " .. r[2], r[3]); return true end
        end
        return false   -- another line about them: still waiting
      end },
    { "starts", "You found nobody in this world by the name ", function()
        report(N .. " is not online", "offline"); return true end },
    { "contains", "ou dont see a player with that name.", function()
        report("can't see " .. N, "unseen"); return true end },
  })
end
-- After group leader <name> (as sent, lowercase - the game's not-found
-- line repeats it as typed: "palvozser was not found.", seen live when
-- they were invisible to you)
local function watch_leader(name)
  local N = cap(name)
  watch({
    { "starts", "You have promoted " .. N .. " to leader", function() return true end },
    { "exact", name .. " was not found.", function()
        gt("Leader change failed: I can't see " .. N .. " (invisible to me?)."); return true end },
  })
end
local function watch_rename()
  watch({
    { "starts", "A group already exists with the name ", function()
        gt("Rename failed: that name is taken."); return true end },
    { "starts", "Group name cannot be more than 25 characters.", function()
        gt("Rename failed: 25 characters at most."); return true end },
  })
end

-- Tell: the passphrase
local function on_tell(text)
  local who, said = text:match("^(%a+) tells you '(.*)'$")
  if not who then return end
  local name = who:lower()
  last_teller = name
  local c = conf()
  if trim(said):lower() ~= phrase(c):lower() then return end
  local l = view.get("group.leader")
  if not l then
    if dbg.on then dbg.log("tell from " .. who .. ": not grouped, nothing sent") end
    return
  end
  if l ~= game.name then
    local shown = leader_shown(l)
    if dbg.on then dbg.log("tell from " .. who .. ": not leading, told them " .. shown) end
    later(function() tell(name, "The group leader is " .. shown .. ".") end)
    return
  end
  if lists.blacklist[name] then
    say("[inviter] " .. who .. " asked for an invite: blacklisted, none sent.")
    return
  end
  if dbg.on then dbg.log("tell from " .. who .. ": inviting") end
  later(function()
    if not leading() then return end
    send("group invite " .. name)
    say("[inviter] invited " .. who .. " (asked by tell).")
    watch_invite(name, function(reason, kind)
      if kind == "other" or kind == "invited" then
        tell(name, "Invite failed: " .. reason .. ".")
      elseif kind == "unseen" and last_teller == name then
        send("reply " .. prefix(conf()) .. "Invite failed: I can't see you.")
      end
    end)
  end)
end

-- Gtell: a command
local function ihelp(arg)
  local c = conf()
  if arg and HELP[arg] then
    gt(HELP[arg] .. " (" .. (arg == "ihelp" and "all" or level(c, arg)) .. ")")
    return
  end
  local parts = {}
  for _, cmd in ipairs(ORDER) do parts[#parts + 1] = cmd .. " (" .. level(c, cmd) .. ")" end
  gt("Commands: " .. table.concat(parts, ", ") .. ". gt ihelp <command> for one.")
end

local function on_gtell(text, raw)
  local who, said = text:match("^%(Group%) (%a+): '(.*)'$")
  if not who then return end
  said = trim(said)
  local sender = who:lower()
  local me = sender == game.name
  local c = conf()
  if me then   -- the module's own notices come back as yours: skipped
    local p = trim(colors.uncolor(prefix(c)))
    if said:sub(1, #p) == p then return end
  end
  local cmd, rest = said:match("^(%a+)%s*(.-)$")
  cmd = cmd and cmd:lower()
  if not (cmd and HELP[cmd]) then return end
  if lists.blacklist[sender] then
    if dbg.on then dbg.log("gtell " .. cmd .. " from " .. who .. ": blacklisted") end
    return
  end
  if cmd == "ihelp" then
    later(function() ihelp(clean_name(rest:match("^%S*"))) end)
    return
  end
  local lv = level(c, cmd)
  if not (me or lv == "all" or (lv == "trusted" and lists.trusted[sender])) then
    if dbg.on then dbg.log("gtell " .. cmd .. " from " .. who .. ": refused (" .. lv .. ")") end
    later(function() gt("Sorry " .. who .. ", " .. cmd .. " is " .. (lv == "leader" and "for the leader only." or "for trusted members only.")) end)
    return
  end
  if dbg.on then dbg.log("gtell " .. cmd .. " from " .. who .. ": " .. rest) end

  if cmd == "rename" then
    -- the member's text with its colors: the raw message's codes made
    -- Aardwolf's again, the text after the command word to the last quote
    local name = colors.ansi_aard(raw):match("^.-: '%s*%a+%s+(.*)'")
    name = name and trim(esc(name))
    if not name or name == "" then return end
    later(function()
      if not leading() then return end
      gt(who .. " asked to rename the group to " .. name .. "@w")
      send("group rename " .. name .. "@w")
      watch_rename()
    end)
    return
  end
  local target = clean_name(rest:match("^%S*"))
  if cmd == "flag" then
    if target ~= "public" and target ~= "private" then return end
    later(function()
      if not leading() then return end
      gt(who .. " asked to make the group " .. target)
      send("group flag " .. target)
    end)
    return
  end
  if cmd == "leader" and target == "me" then target = sender end
  if not target then return end
  if cmd == "invite" and lists.blacklist[target] then
    later(function() gt(cap(target) .. " is blacklisted: no invite sent.") end)
    return
  end
  local T = cap(target)
  local asked = cmd == "leader" and ("make " .. T .. " leader")
    or cmd == "cancel" and ("cancel " .. T .. "'s invite")
    or (cmd .. " " .. T)   -- invite, kick
  later(function()
    if not leading() then return end
    gt(who .. " asked to " .. asked .. ".")
    send("group " .. cmd .. " " .. target)
    if cmd == "invite" then
      watch_invite(target, function(reason) gt("Invite failed: " .. reason .. ".") end)
    elseif cmd == "leader" then
      watch_leader(target)
    end
  end)
end

-- On or off: on at Rune's start, kept in rune.session so a /reload keeps
-- it. Published as inviter.on for the INV light
local SESSION = "inviter_on"
local on = rune.session.get(SESSION) ~= "off"
theme.define("inviter", "INV (list pane)", {
  { "on", colors.mix(theme.black_tc, colors.bg(theme.cyan)), "INV: inviter is on" },
})
local V = view.provides("inviter", "the inviter switch", {
  ["inviter.on"] = { "boolean", "inviter acts on tells and gtells" },
})
V.set("inviter.on", on)
local function switch(want)
  if want == on then return end
  on = want
  rune.session.set(SESSION, on and "on" or "off")
  V.set("inviter.on", on)
  V.publish()
end

-- Checks first, cheapest first: on, the channel, grouped, leading (for a
-- gtell) - colors are stripped only for what can matter
rune.gmcp.on("comm.channel", function(d)
  if not on or type(d) ~= "table" then return end
  local chan = d.chan
  if chan ~= "tell" and chan ~= "gtell" then return end
  local msg = d.msg
  if type(msg) ~= "string" then return end
  if chan == "tell" then
    on_tell(trim(colors.strip(msg)))   -- every tell: the last teller is kept
  elseif leading() then
    on_gtell(trim(colors.strip(msg)), msg)
  end
end, { name = "inviter_channel" })

-- The commands
local function list_cmd(kind, rest)
  local other = kind == "trusted" and "blacklist" or "trusted"
  local verb, who = rest:match("^(%a+)%s+(%S+)$")
  verb = verb and verb:lower()
  if rest == "" then
    local names = sorted(lists[kind])
    say("[inviter] " .. kind .. ": " .. (names[1] and table.concat(names, ", ") or "none") .. ".")
    return
  end
  local name = clean_name(who)
  if not (name and (verb == "add" or verb == "remove")) then
    warn("[inviter] inviter " .. kind .. " [add|remove <name>] - a name is letters only.")
    return
  end
  if verb == "add" then
    if lists[kind][name] then say("[inviter] " .. name .. " is already on " .. kind .. "."); return end
    lists[kind][name] = true
    local moved = lists[other][name]
    lists[other][name] = nil
    if save() then
      say("[inviter] " .. name .. " added to " .. kind .. (moved and " (taken off " .. other .. ")." or "."))
    end
  else
    if not lists[kind][name] then say("[inviter] " .. name .. " isn't on " .. kind .. "."); return end
    lists[kind][name] = nil
    if save() then say("[inviter] " .. name .. " removed from " .. kind .. ".") end
  end
end

local function status()
  local c = conf()
  say("[inviter] " .. (on and "on" or "off") .. (leading() and ", you lead." or ", you're not leading.")
    .. " Passphrase: " .. phrase(c) .. ".")
  local parts = {}
  for _, cmd in ipairs(ORDER) do parts[#parts + 1] = cmd .. " " .. level(c, cmd) end
  say("[inviter] levels: " .. table.concat(parts, ", ") .. ".")
  local t, b = sorted(lists.trusted), sorted(lists.blacklist)
  say("[inviter] trusted: " .. (t[1] and table.concat(t, ", ") or "none")
    .. ". Blacklist: " .. (b[1] and table.concat(b, ", ") or "none") .. ".")
  if queue[1] then say("[inviter] " .. #queue .. " request(s) held for the fight's end.") end
end

rune.alias.exact("inviter", function(args)
  local first, rest = trim(args or ""):match("^(%S*)%s*(.-)$")
  first = first:lower()
  if first == "on" or first == "off" then
    switch(first == "on")
    say("[inviter] " .. first .. ".")
  elseif first == "trusted" or first == "blacklist" then
    list_cmd(first, rest)
  elseif first == "" then
    status()
  else
    warn("[inviter] inviter [on|off] | inviter trusted|blacklist [add|remove <name>]")
  end
end)

local help = require("client.help")
help.add("inviter", "inviter [on|off] | inviter trusted|blacklist [add|remove <name>]",
  "group invites by tell (the passphrase) and group commands members send by gtell (gt ihelp), while you lead; on at start, INV on the group title while on. Alone: the status, levels and lists. The lists are private/moduledata/inviter/lists.lua; the passphrase, prefix and levels your character's inviter section")

return {}
