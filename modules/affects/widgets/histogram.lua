-- The expiry histogram (require("modules.affects.widgets.histogram")): how
-- many good spells and skills (not the tracked ones, which have their own
-- times) run out within 30 s, 1, 2, 5, 10 min (exactly 60 s left is 1m),
-- a bar per band.
local widget = require("client.ui.widget")
require("client.ui.templates.barchart")
local theme = require("client.ui.theme")
local P = require("modules.affects.process")

local RED, YEL, GRN = theme.danger, theme.caution, theme.good
return widget.barchart {
  source = { "subclass", "affects" }, every = 1, values = P.moments, scale = P.cfg.per_block or 2, cells = 10,
  buckets = { 30, 60, 120, 300, 600 }, moments = true, sorted = true,
  labels = { "30s", "1m", "2m", "5m", "10m" }, colors = { RED, RED, YEL, GRN, GRN }, zero = theme.unavailable,
}
