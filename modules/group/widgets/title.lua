-- The group's name (require("modules.group.widgets.title")): in the game's
-- colors, underlined, centered on a dim band and cut to the width; "not
-- in a group", muted, when not.
local widget = require("client.ui.widget")
require("client.ui.templates.banner")

return widget.banner { source = { "group.in", "group.title" }, style = "group.title", band = "group.title_band",
  missing = "not in a group" }
