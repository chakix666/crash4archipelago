-- SHARED UI HELPERS for the in-game UI files (ui_feed, ui_items, ui_status, ui_connectbox, ui_chat).
--
-- What UI experiment 1 (2026-11-28, the former ui_overlay.lua; its tries are in the git history) taught us:
--   * Widgets we add are only drawn inside an Overlay panel: on the map the map screen's Overlay_Button_Bottom_Left
--     (feed, chat) and Overlay_Button_Bottom_Right (items panel, status, connect box); in levels the HUD's root
--     Overlay. Widgets added to a CanvasPanel never show, nor does a screen of our own.
--   * Colours: write the numbers into the widget's own colour struct (a new table arrives as zeros), in Unreal's
--     "linear" colour numbers (Diag.ui_linear). Font: the game's UI_Body_Font via the widget's Font struct.
-- More in docs/FINDING_HOOKS.md ("Drawing on screen") and docs/ROADMAP.md (Findings).
local Diag = require("diag")

-- Archipelago's colours (worlds/crash4/feed.py COLOURS), as hex, plus our own (grey for missing items and hints,
-- amber for "in progress" / "needs you").
Diag.ui_colours = {
  magenta = "EE00EE", yellow = "FAFAD2", plum = "AF99EF", slateblue = "6D8BE8", cyan = "00EEEE",
  salmon = "FA8072", green = "00FF7F", blue = "6495ED", red = "EE0000", orange = "FF7700", white = "FFFFFF",
  grey = "6E6E6E", amber = "FFD24D",
}

-- Unreal wants "linear" colour numbers; a hex colour is sRGB, so convert (else the colours look washed out).
function Diag.ui_linear(hex)
  local function ch(i)
    local v = tonumber(hex:sub(i, i + 1), 16) / 255
    if v <= 0.04045 then return v / 12.92 end
    return ((v + 0.055) / 1.055) ^ 2.4
  end
  return { R = ch(1), G = ch(3), B = ch(5), A = 1.0 }
end

return Diag
