-- Weapons for dt (modules/eq/init.lua), by item id - kept in your eqbag. One per
-- damage type. Copy to private/playerdata/characters/<name>/weapons.lua.
return {
  primary = 1111111111,   -- what dt reset wields
  types = {
    pierce = 1111111111,
    holy   = 2222222222,
    cold   = 3333333333,
  },
  -- shortcuts: d1 .. d6 = dt <type>
  keys = { "pierce", "holy", "cold" },
}
