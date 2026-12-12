-- The crit alert (require("client.alerts.widgets.crit")), an info pane
-- item: the title, then the text wrapped, flashing black on red each
-- second. A builder: c:add(it) fills c.
require("client.ui.templates.block")

return function(c)
  c:block { source = { "alert.crit.title", "alert.crit.text" }, style = "alert", flash = "danger" }
end
