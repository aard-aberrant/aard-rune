-- The warn alert (require("client.alerts.widgets.warn")), an info pane
-- item: the title, then the text wrapped, flashing black on yellow each
-- second. A builder: c:add(it) fills c.
require("client.ui.templates.block")

return function(c)
  c:block { source = { "alert.warn.title", "alert.warn.text" }, style = "alert_caution", flash = "caution" }
end
