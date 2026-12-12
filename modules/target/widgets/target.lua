-- The target (require("modules.target.widgets.target")): "TGT " and its
-- name (or keyword), cut to 29 columns; nothing while none is set.
local widget = require("client.ui.widget")
require("client.ui.templates.value")
local theme = require("client.ui.theme")
local colors = require("client.ui.colors")
local width = require("client.ui.screen").width

local function show(s)
  if width(s) > 25 then s = colors.crop(s, 24) .. "…" end
  return s
end

return widget.value { source = "target.name", label = "TGT ", label_color = theme.muted, show = show }
