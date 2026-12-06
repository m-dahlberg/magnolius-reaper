-- @noindex
-- Plugin Manager -- when to take keyboard focus back. No `reaper` anywhere.
--
-- The numpad only reaches the panel while the panel's window has focus, and
-- plenty takes it away: a plugin's floating window opening after an insert, an
-- FX chain window, a click on a track in the arrange view. Without it, the next
-- numpad 2 goes to REAPER's own binding for that key instead of the panel.
--
-- So the panel takes focus back (pm/window.lua) whenever it has been without it
-- for a moment.
-- Two things shape "a moment":
--
--   DELAY   wait this long after focus is lost before taking it back. A click
--           in REAPER is still in progress when focus moves; reclaiming inside
--           the click fights the user for the mouse. A third of a second is
--           long enough for the click to finish and short enough that the very
--           next key press lands in the panel.
--   RETRY   after a request, wait this long before the next. The window manager
--           is allowed to refuse -- another application is active, say, and a
--           desktop that guards against focus stealing will decline for an
--           app that was not asked -- and asking sixty times a second would
--           flash the taskbar for as long as it says no.
--
-- It is off by switch, not by detection: ReaImGui cannot say whether the
-- application that has focus is REAPER's, and REAPER's own foreground-window
-- call reports its main window whatever the desktop is doing. Measured with
-- another application in front, it still said REAPER.

local M = {}

M.DELAY = 0.3
M.RETRY = 1.0

function M.new() return { since = nil } end

-- Called once per frame. Returns true when the panel should ask for focus now.
--   focused  does the panel's window have it this frame
--   keep     is the user's "keep focus" setting on
--   t        the time, in seconds, from any steady clock
function M.step(f, focused, keep, t)
  if focused or not keep then
    f.since = nil
    return false
  end
  if f.since == nil then
    f.since = t
    return false
  end
  if t - f.since >= M.DELAY then
    -- Next ask is RETRY from now, not DELAY: the first is prompt, the rest patient.
    f.since = t + (M.RETRY - M.DELAY)
    return true
  end
  return false
end

return M
