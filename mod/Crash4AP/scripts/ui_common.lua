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

-- ------------------------------------------------------------------ boxes in levels (F1 / F2, 2026-11-29)
-- The level screen (the HUD's root Overlay): the feed's place when it has one, else looked for once (on a key press).
function Diag.ui_level_host(AP)
  local U = require("util")
  local host = Diag.feed_host
  if host and host.kind == "level" and U.valid(host.overlay) then return host end
  host = Diag.feed_find_host and Diag.feed_find_host(AP)
  if host and host.kind == "level" then
    if not Diag.feed_host then Diag.feed_host = host end
    return host
  end
  return nil
end

-- Freeze the level while a box is open in it, so nothing moves while the player types (owner's wish: F1 / F2 in
-- levels too). Not Unreal's real pause: if that also stopped UE4SS's "run on the game thread" (our keys, the box's
-- checks), a box could never be closed again. Instead the game's clock is slowed almost to a stop
-- (GameplayStatics.SetGlobalTimeDilation 0.0001, Unreal's lowest): enemies and hazards stand still, the game keeps
-- ticking. The speed before is kept and put back (the Kupuna-Wa mask slows time too). On the map: not used.
Diag.ui_pause_in_levels = true
Diag.ui_freeze_dilation = 0.0001
function Diag.ui_pause(AP, on, pc)
  if not Diag.ui_pause_in_levels then return false end
  local gs = StaticFindObject("/Script/Engine.Default__GameplayStatics")
  local ok, err = pcall(function()
    if on then
      Diag.ui_speed_before = gs:GetGlobalTimeDilation(pc)
      gs:SetGlobalTimeDilation(pc, Diag.ui_freeze_dilation)
    else
      gs:SetGlobalTimeDilation(pc, Diag.ui_speed_before or 1.0)
    end
  end)
  AP.log("[ui] level " .. (on and "frozen" or "running again") .. " for a box (speed before "
    .. tostring(Diag.ui_speed_before) .. "): " .. (ok and "ok" or ("FAILED " .. tostring(err))))
  return ok
end

-- The screen changed (map <-> level, or a new level) while a box was open: the box and its screen are gone. Forget
-- it, never touch its widgets (a freed widget crashes the game, see the items panel crash of 2026-11-29); give the
-- game its input back with the player controller of the new screen.
function Diag.ui_boxes_forget()
  if not (Diag.cbox or Diag.chat) then return end
  local AP = Diag.AP
  Diag.cbox, Diag.chat = nil, nil
  Diag.typing = false
  Diag.feed_lift = 0
  pcall(function()
    local pc = FindFirstOf("LavaPlayerController") or FindFirstOf("PlayerController")
    Diag.ui_input_lib():SetInputMode_GameOnly(pc)
    pc.bShowMouseCursor = false
  end)
  if AP then AP.log("[ui] the screen changed with a box open: box forgotten, game input back") end
end

return Diag
