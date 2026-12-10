-- Equipment sets for eqwear (modules/eq/init.lua): set -> wear location -> { id, name }.
-- A set is a level (used from that level up to the next saved one) or a name
-- (only when asked for: eqwear titan). Written by eqsave - wear the set, then
-- eqsave <level | name>; hand-editable. Copy to private/playerdata/characters/<name>/eqsets.lua, or let
-- eqsave make it.
return {
  [201] = {
    [1] = { id = 1111111111, name = "a helmet" },
    [19] = { id = 2222222222, name = "a ring" },
    [20] = { id = 3333333333, name = "another ring" },
    [24] = { id = 4444444444, name = "a sword" },
  },
}
