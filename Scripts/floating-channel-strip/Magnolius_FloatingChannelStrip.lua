-- @description Floating Channel Strip
-- @author Magnolius
-- @version 1.0
-- @link GitHub https://github.com/m-dahlberg/magnolius-reaper
-- @provides
--   [nomain] fcs/*.lua
-- @about
--   Floats one plugin, the channel strip you keep on every track, at a fixed
--   place on the screen, and follows the track selection: select another track
--   and the same plugin on that track takes its place.
--
--   Bind this action to a key. Press it to start, press it again to stop; the
--   window closes with the script. With several tracks selected the first one
--   is used, and with several copies of the plugin on it the first copy.
--
--   Set the plugin name and the screen position in the settings at the top of
--   the script. Positioning needs the js_ReaScriptAPI extension.
--
--   Licensed GPL-3.0-or-later.
-- @changelog
--   Initial ReaPack release

-- ===========================================================================
-- SETTINGS
-- ===========================================================================

-- Part of the plugin's name, as it appears in the FX chain. Case does not
-- matter, and a part is enough: "channel eq" finds "JS: Channel EQ (Magnolius)".
local PLUGIN_NAME = "VST3: RF-E STRIP (Riverflux Audio)"

-- Where the top-left corner of the floating window goes, in screen pixels
-- from the top-left of the primary monitor. A monitor to the left of or above
-- the primary one has negative coordinates. Set either to nil to leave the
-- window wherever REAPER puts it.
local WINDOW_X = 1900
local WINDOW_Y = 90

-- ===========================================================================

local src = debug.getinfo(1, "S").source:match("^@(.+)$")
local script_dir = src:match("^(.*[/\\])")
package.path = script_dir .. "?.lua;" .. package.path

local Strip = require "fcs.strip"

-- Running the action again stops this instance, without a prompt, and does not
-- start another. That is the toggle: one key to start, the same key to stop.
reaper.set_action_options(1)

if WINDOW_X and WINDOW_Y and not reaper.JS_Window_Move then
  reaper.MB("Placing the window needs the js_ReaScriptAPI extension, which is "
         .. "not installed. Get it from ReaPack (ReaTeam Extensions).\n\n"
         .. "The plugin will still float, wherever REAPER puts it.",
            "Floating Channel Strip", 0)
end

-- Lights the toolbar button or menu tick bound to this action, if any. A
-- script run from the editor has command id 0 and nothing to light.
local function set_toggle(on)
  local _, _, sec, cmd = reaper.get_action_context()
  if cmd and cmd ~= 0 then
    reaper.SetToggleCommandState(sec, cmd, on and 1 or 0)
    reaper.RefreshToolbar2(sec, cmd)
  end
end

local strip = Strip.new(reaper, { plugin = PLUGIN_NAME, x = WINDOW_X, y = WINDOW_Y })

set_toggle(true)
reaper.atexit(function()
  strip.close()
  set_toggle(false)
end)

local function loop()
  strip.tick()
  reaper.defer(loop)
end
loop()
