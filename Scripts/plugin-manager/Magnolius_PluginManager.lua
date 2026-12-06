-- @description Plugin Manager
-- @author Magnolius
-- @version 1.0
-- @link GitHub https://github.com/m-dahlberg/magnolius-reaper
-- @provides
--   [nomain] pm/*.lua
-- @about
--   Nine named plugin categories of nine plugins each, on a small popup panel
--   you drive entirely from the numpad. Bind numpad + to this action: the first
--   press opens the panel, the next closes it. Numpad 1-9 opens a category,
--   numpad 1-9 again inserts that plugin on every selected track, and
--   numpad / goes back.
--
--   Fill the slots in Edit mode, by dragging plugins in from the installed
--   list or from the selected track's FX chain, or by clicking one and then a
--   slot. Category names are editable too.
--
--   Slots are global, not per project: a plugin is installed on the machine,
--   so its slot means the same thing in every session.
--
--   Requires ReaImGui, which ReaPack will not install for you - get it from
--   the ReaTeam Extensions repository.
--
--   Licensed GPL-3.0-or-later.
-- @changelog
--   Initial ReaPack release

-- Plugin Manager
-- Numpad-driven plugin launcher: numpad + opens and closes the panel, 1-9
-- picks a category and then a plugin, / goes back.

local src = debug.getinfo(1, "S").source:match("^@(.+)$")
local script_dir = src:match("^(.*[/\\])")

if not reaper.ImGui_GetBuiltinPath then
  reaper.MB("This script requires ReaImGui. Install it from ReaPack.",
            "Plugin Manager", 0)
  return
end

package.path = script_dir .. "?.lua;"
            .. reaper.ImGui_GetBuiltinPath() .. "/?.lua;"
            .. package.path

local Instance = require "pm.instance"

-- Pressed while a panel is already open: ask it to close, and stop. This is
-- what makes the one key both open and close it.
if not Instance.claim() then return end

local ImGui = require "imgui" "0.9"
local UI = require "pm.ui"

UI.start(ImGui, script_dir)
