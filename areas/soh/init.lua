-- School of Horror mob keywords. Its mobs have hidden keywords; yours are
-- in private/areas/soh/keywords.lua (mob name -> keyword). A name
-- is kept as its last word, lower case ("evil euphonix", "an evil form of
-- sagen": the same mobs as euphonix, sagen).
--   soh                  how many are saved
--   soh <mob>            its keyword: that name, else every name containing it (20 at most)
--   soh <mob> <keyword>  save it (the first word is the mob, the rest the
--                        keyword); the file is rewritten whole, sorted
-- Quest, campaign and target get a mob's keyword through
-- areas.mob_keyword: this registers it (areas.add_mob_keyword).

local util = require("client.util")
local theme = require("client.ui.theme")
local areas = require("modules.core.areas")   -- same_area, add_mob_keyword

local say, warn = util.say, util.warn
local FILE = util.private .. "/areas/soh/keywords.lua"
local kw = util.own_data(FILE, "[soh]", { "soh" })

local function short(name)
  return (util.trim(name):lower():match("(%S+)$")) or ""
end

local HEADER = [[
-- School of Horror mob keywords (areas/soh/init.lua): mob name (lower case,
-- its last word only - "evil euphonix" is euphonix) -> its hidden keyword.
-- soh <mob> <keyword> adds one and rewrites this file; hand-editing works
-- too, then /reload.
]]
local function save()
  local names = {}
  for n in pairs(kw) do names[#names + 1] = n end
  table.sort(names)
  return util.write_file(FILE, function(fh)
    local ok, err = fh:write(HEADER, "return {\n")
    for _, n in ipairs(names) do
      if ok then ok, err = fh:write(string.format("  [%q] = %q,\n", n, kw[n])) end
    end
    if ok then ok, err = fh:write("}\n") end
    return ok, err
  end, "[soh]")
end

rune.alias.exact("soh", function(args)
  local mob, key = util.trim(args):match("^(%S+)%s+(.+)$")
  if mob then
    mob = mob:lower()
    local was = kw[mob]
    if was == key then say("[soh] " .. mob .. " is already " .. key .. "."); return end
    kw[mob] = key
    if not save() then kw[mob] = was; return end   -- it said why
    say("[soh] saved " .. mob .. " = " .. key .. (was and (" (was " .. was .. ")") or "") .. ".")
    return
  end
  local q = short(args)
  if q == "" then
    local n = 0
    for _ in pairs(kw) do n = n + 1 end
    say("[soh] " .. n .. " mob keywords saved. soh <mob> looks one up.")
    return
  end
  if kw[q] then rune.echo(q .. ": " .. theme.found(kw[q])); return end
  local hits = {}
  for n in pairs(kw) do if n:find(q, 1, true) then hits[#hits + 1] = n end end
  if #hits == 0 then warn("[soh] nothing saved for \"" .. q .. "\"."); return end
  table.sort(hits)
  for i = 1, math.min(#hits, 20) do rune.echo(hits[i] .. ": " .. theme.found(kw[hits[i]])) end
  if #hits > 20 then rune.echo(theme.muted("[soh] ... and " .. (#hits - 20) .. " more - type more of the name.")) end
end)

-- The word to try: a note in brackets dropped ("weirdcode [magic immune]"),
-- then the first of several keywords ("KILLER Princess": KILLER; "A / B": A)
local function keyword(name)
  local k = kw[short(name or "")]
  if not k then return nil end
  return (k:gsub("%b[]", ""):match("^[^%s/]+"))
end
areas.add_mob_keyword(function(name, zone)
  return areas.same_area(zone, "soh") and keyword(name) or nil
end)

-- Help (client/help.lua): /help
local help = require("client.help")
help.add("soh", "soh [mob [keyword]]", "School of Horror mob keywords: how many are saved, a mob's (any name containing it), or save one (the first word is the mob, the rest the keyword)")

return true
