-- Portals (modules/travel/init.lua: routes and portal). Copy to
-- private/playerdata/characters/<name>/portals.lua. The portals come from portalbag in your character's file.
return {
  default_portal = "1234567890",   -- the portal you keep worn (its item id): routes enter it

  -- Route costs, counted in rooms walked: a portal from the bag is used only
  -- when it saves more than portal_cost - 1 rooms (get, hold, enter, rem,
  -- put, hold = 6 commands). The held default portal and home cost 1
  portal_cost = 6,

  -- "words" = { obj = item id or keyword, lvl = tier level, vnum = where it lands }.
  -- The words are what portal <name> and g match. A limited-use portal has
  -- zone instead of vnum: routes never spend it; g <zone> uses it.
  portals = {
    ["some area"] = { obj = "1111111111", lvl = 50, vnum = 23456 },
    ["other area other"] = { obj = "keyword", lvl = 100, vnum = 34567 },
    limited = { obj = "keyword", lvl = 1, zone = "limitedzone" },
  },
}
