-- REC (require("client.log.widgets.rec")): a /log open, flashing each
-- second; dim when not logging.
local widget = require("client.ui.widget")
require("client.ui.templates.indicator")
local theme = require("client.ui.theme")
local P = require("client.ui.process")
local REC = require("client.log.format")

return widget.indicator { source = "log.open", every = 1, text = "REC", process = P.flash,
  colors = { [2] = REC.on, [1] = REC.flash, [0] = theme.off } }
