-- @noindex
-- Plugin Manager -- one panel, opened and closed by the same key.
--
-- numpad + is bound to the script in REAPER's Actions list, so every press runs
-- the script afresh. The first run opens the panel; a run that finds a panel
-- already alive must not open a second one -- it asks the live one to close and
-- exits. That is the whole toggle.
--
-- "Alive" is a heartbeat the running panel writes every frame to a
-- NON-persistent ExtState: it dies with REAPER, so a crash can never leave a
-- panel that "is running" next session. A beat older than STALE seconds means
-- the panel is gone (crashed, or terminated from the Actions list) and the
-- launcher takes over.
--
-- The panel gets numpad + itself too, while it has focus -- ReaImGui sees the
-- key before REAPER does. This path is for when focus is elsewhere.

local M = {}

M.SECTION = "plugin_manager_run"
-- Generous on purpose. A panel that is alive but stalled -- REAPER busy loading a
-- plugin window -- writes no heartbeat for as long as it is stalled, and a launch
-- that read that as "gone" would open a SECOND panel on top of the first. Two
-- panels double every key. A panel that really is gone clears its beat in
-- atexit, so a long window costs nothing on the normal path.
M.STALE = 3.0

local function now() return reaper.time_precise() end

-- True when a live panel exists.
function M.alive()
  local beat = tonumber(reaper.GetExtState(M.SECTION, "alive"))
  return beat ~= nil and now() - beat < M.STALE
end

-- Called first thing by the launcher. Returns true if this run should open the
-- panel; false if it asked an existing one to close and should simply exit.
function M.claim()
  if M.alive() then
    reaper.SetExtState(M.SECTION, "close", "1", false)
    return false
  end
  reaper.DeleteExtState(M.SECTION, "close", false)   -- a stale request from last time
  M.beat()
  return true
end

function M.beat()
  reaper.SetExtState(M.SECTION, "alive", string.format("%.4f", now()), false)
end

-- True once, when another launch has asked this panel to close.
function M.close_requested()
  if reaper.GetExtState(M.SECTION, "close") ~= "1" then return false end
  reaper.DeleteExtState(M.SECTION, "close", false)
  return true
end

function M.release()
  reaper.DeleteExtState(M.SECTION, "alive", false)
  reaper.DeleteExtState(M.SECTION, "close", false)
end

-- Lights the toolbar button / menu tick bound to this action, when there is
-- one. get_action_context reports command id 0 for a script run from the
-- editor or the test harness, which has nothing to light.
function M.set_toggle(on)
  local _, _, sec, cmd = reaper.get_action_context()
  if cmd and cmd ~= 0 then
    reaper.SetToggleCommandState(sec, cmd, on and 1 or 0)
    reaper.RefreshToolbar2(sec, cmd)
  end
end

return M
