-- Gnomalin, always loaded (modules/core/areas/init.lua lists it): gnom works from
-- anywhere.
--   gnom   home, then to the gnome airship and aboard (the airship isn't on
--          the map, so g can't route there)

rune.alias.exact("gnom", function()
  rune.send_raw("home\ndown\nrt gnom\ns\nw\nboard airship")
end)

require("client.help").add("gnom", "gnom", "home, then to the gnome airship and aboard (it isn't on the map)")
