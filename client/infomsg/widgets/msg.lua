-- Infomsg (require("client.infomsg.widgets.msg")), an info pane item: up
-- to 4 lines of your own text (/infomsg), each cut to the pane's width. A
-- builder: c:add(it) fills c.
require("client.ui.templates.text")

return function(c)
  for k = 1, 4 do c:text { y = "next", source = "infomsg.line" .. k, w = "*" } end
end
