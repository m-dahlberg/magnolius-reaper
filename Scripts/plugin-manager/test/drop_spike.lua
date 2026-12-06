-- Plugin Manager -- can a drag FROM REAPER reach a ReaImGui window?
--
-- A manual probe, not a suite. Run it from the Actions list (Load ReaScript),
-- then drag a plugin from REAPER's Add FX browser, and from a track's FX chain,
-- onto the box. It reports what, if anything, arrived.
--
-- ReaImGui accepts OS file drops and its own payloads. REAPER's FX browser and
-- FX chain are expected to use an internal drag neither can see, in which case
-- the box stays empty and the panel's own drag lists are the way to fill a slot.
-- If something DOES arrive, the slot targets in pm/ui.lua can take it directly.
-- Close the window to stop.

if not reaper.ImGui_GetBuiltinPath then
  reaper.MB("ReaImGui is required.", "drop spike", 0)
  return
end
package.path = reaper.ImGui_GetBuiltinPath() .. "/?.lua;" .. package.path
local ImGui = require "imgui" "0.9"

local ctx = ImGui.CreateContext("drop spike")
local log = {}

local function loop()
  ImGui.SetNextWindowSize(ctx, 420, 260, ImGui.Cond_FirstUseEver)
  local visible, open = ImGui.Begin(ctx, "drop spike", true)
  if visible then
    ImGui.Text(ctx, "Drag a plugin from REAPER onto this box")
    ImGui.Button(ctx, "drop here", -1, 80)
    if ImGui.BeginDragDropTarget(ctx) then
      local rv, count = ImGui.AcceptDragDropPayloadFiles(ctx)
      if rv then
        for i = 0, count - 1 do
          local _, path = ImGui.GetDragDropPayloadFile(ctx, i)
          log[#log + 1] = "file: " .. tostring(path)
        end
      end
      ImGui.EndDragDropTarget(ctx)
    end
    ImGui.Separator(ctx)
    if #log == 0 then
      ImGui.TextColored(ctx, 0x808080FF, "nothing has arrived")
    end
    for i = math.max(1, #log - 8), #log do ImGui.Text(ctx, log[i]) end
    ImGui.End(ctx)
  end
  if open then reaper.defer(loop) end
end

reaper.defer(loop)
