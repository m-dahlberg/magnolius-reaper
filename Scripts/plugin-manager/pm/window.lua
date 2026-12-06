-- @noindex
-- Plugin Manager -- putting the panel's window back in front, with the keyboard.
--
-- ReaImGui's own SetNextWindowFocus cannot do this. Measured on REAPER 7.75
-- under GNOME on Wayland: asked while the panel is unfocused, ImGui marks the
-- window focused for ONE frame, the OS reports it unfocused the next, and
-- REAPER's main window stays in front -- so the title bar flashes once per
-- request and nothing else happens. (Asked while the panel IS focused it is
-- worse: focus moves to the main window.) That is a desktop refusing a
-- program's request to take focus, and ImGui has no other way to ask.
--
-- js_ReaScriptAPI's JS_Window_SetForeground goes through the window system as
-- REAPER's own window and is allowed: same machine, the panel took foreground
-- and kept it, and JS_Window_SetFocus did the same. So this is the one place
-- the panel uses that extension, and it is optional -- without it the panel
-- still works and Keep focus is simply unavailable. Track Manager avoids the
-- extension for good reason (it polled the keyboard globally); this only
-- raises a window the panel itself owns.
--
-- The window is found by its exact title, because ReaImGui does not hand out a
-- native handle. The handle is cached and re-checked with JS_Window_IsWindow,
-- since the window is destroyed and recreated if the panel is closed and run
-- again.

local M = {}

local cached

function M.available()
  return reaper ~= nil and reaper.JS_Window_Find ~= nil
     and reaper.JS_Window_SetForeground ~= nil
     and reaper.JS_Window_IsWindow ~= nil
end

-- Returns true if a window with that title was found and raised.
function M.raise(title)
  if not M.available() then return false end
  if not cached or not reaper.JS_Window_IsWindow(cached) then
    cached = reaper.JS_Window_Find(title, true)      -- exact match
  end
  if not cached then return false end
  reaper.JS_Window_SetForeground(cached)
  return true
end

function M.forget() cached = nil end

return M
