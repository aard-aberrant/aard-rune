-- Quests and campaigns (require("modules.cpquest")): the game's assigned
-- targets - each one made the target (modules/target) and gone to, its
-- area, then on a second go its room; the info pane shows it.
--   quest.lua     GMCP comm.quest: qx, qc, the quest lines, QST
--   campaign.lua  the cp check reply: cn, its kills
--   widgets/      QST (status row 1), quest and campaign (info pane items)
--   process.lua / format.lua   both one's display pieces (widgets/)

require("modules.cpquest.quest")
require("modules.cpquest.campaign")
