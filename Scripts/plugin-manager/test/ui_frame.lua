-- Plugin Manager -- one panel frame against a stub ImGui.
--
-- The panel needs a real context and a defer loop to run for real, so no suite
-- can drive it properly. What it does not need is a real ImGui to *fail*:
-- every way a panel like this has broken is a Lua error inside frame() -- a
-- field renamed out from under a control, an unbalanced stack -- and all of
-- those raise against a stub just as well.
--
-- Two things make a stub worth having. The `changed` flag flips every control
-- to "the user just moved this", because a stub whose controls always return
-- false never executes the code behind them. And, unlike Track Manager's, THIS
-- stub can press keys: the whole panel is a key-driven state machine, and a
-- test that cannot press 3 cannot say that 3 opens the third category. The
-- project writes are stubbed, so a pressed key records what it would have
-- inserted rather than inserting it.
--
-- Config and Apply are stubbed for the duration. This suite runs inside a live
-- REAPER, so an unstubbed frame would write the user's real settings and put
-- plugins on their real selected tracks.

local Config = require "pm.config"
local Apply  = require "pm.apply"

local M = {}

M.KEY = { close = 620, back = 600, shut = 622, chain = 623 }
function M.digit(i) return 600 + i end

-- A click is named by a fragment of the label ("##slot2"), because the labels
-- carry the plugin's name and format and the test should not have to spell them.
local function hit(clicks, label)
  for fragment in pairs(clicks) do
    if label:find(fragment, 1, true) then return true end
  end
  return false
end

local function make_stub(log, o)
  local stub = {}
  for k, v in pairs({
    Cond_FirstUseEver = 1, Col_Text = 0,
    WindowFlags_TopMost = 0, WindowFlags_NoDocking = 0,
    ChildFlags_Border = 1,
    Col_Button = 21, Col_ButtonHovered = 22, Col_ButtonActive = 23,
    InputTextWithHint = function() end,
    Key_KeypadAdd = M.KEY.close,
    Key_KeypadDivide = M.KEY.shut, Key_KeypadMultiply = M.KEY.chain,
  }) do stub[k] = v end
  for i = 0, 9 do stub["Key_Keypad" .. i] = M.digit(i) end

  local returns = {
    Begin            = function() return true, true end,
    BeginChild       = function() return true end,
    Button           = function(_, label) return hit(o.clicks, label) end,
    SmallButton      = function(_, label) return hit(o.clicks, label) end,
    Selectable       = function(_, label) return hit(o.clicks, label) end,
    Checkbox         = function(_, label, v)
      if o.clicks[label] then return true, not v end
      return o.changed, v
    end,
    InputText        = function(_, _, v) return o.changed, v end,
    InputTextWithHint = function(_, _, _, v) return o.changed, v end,
    IsItemDeactivatedAfterEdit = function() return o.changed end,
    IsAnyItemActive  = function() return o.active end,
    IsKeyPressed     = function(_, key) return o.pressed[key] == true end,
    BeginDragDropSource = function() return o.changed end,
    BeginDragDropTarget = function() return o.drop ~= nil end,
    AcceptDragDropPayload = function() return o.drop ~= nil, o.drop end,
    GetContentRegionAvail = function() return 244, 400 end,
    GetItemRectMin   = function() return 10, 20 end,
    GetItemRectMax   = function() return 110, 80 end,
    CalcTextSize     = function(_, text) return 8 * #text, 14 end,
    GetWindowDrawList = function() return { id = "dl" } end,
    DrawList_AddText = function(_, x, y, col, text)
      log.text[#log.text + 1] = { x = x, y = y, col = col, text = text }
    end,
    DrawList_PushClipRect = function(_, ...) log.clip = (log.clip or 0) + 1 log.clips = log.clips or {} log.clips[#log.clips + 1] = { ... } end,
    DrawList_PopClipRect = function() log.clip = (log.clip or 0) - 1 end,
    CreateContext    = function() return {} end,
  }

  return setmetatable(stub, {
    __index = function(_, key)
      local fn = returns[key]
      if fn then return fn end
      return function(...)
        if key == "PushStyleColor" then
          log.push = log.push + 1
          log.colors[#log.colors + 1] = { which = select(2, ...), col = select(3, ...) }
        end
        if key == "PopStyleColor"  then log.push = log.push - (select(2, ...) or 1) end
        if key == "BeginDisabled"  then log.dis  = log.dis  + 1 end
        if key == "EndDisabled"    then log.dis  = log.dis  - 1 end
        return nil
      end
    end,
  })
end

-- o: { pressed = {[keycode]=true}, clicks = {[label]=true}, changed = bool,
--      active = bool, drop = "payload", cfg = function(cfg) edits it,
--      insert = function(name) -> n, why,
--      chain = function() -> "shown"|"hidden"|nil, n|why,
--      shut = function() -> n, frames = how many frames to render }
-- prepare(ST, cfg) runs after _init and before the frame.
-- Returns ok, err, log, ST, cfg.
function M.run(UI, dir, prepare, o)
  o = o or {}
  o.pressed, o.clicks = o.pressed or {}, o.clicks or {}
  o.changed, o.active = o.changed and true or false, o.active and true or false
  local log = { push = 0, dis = 0, saves = 0, inserts = {}, colors = {}, text = {} }
  local stub = make_stub(log, o)

  local saved = {}
  local function stub_out(tbl, key, fn)
    saved[#saved + 1] = { tbl, key, tbl[key] }
    tbl[key] = fn
  end

  stub_out(Config, "save", function() log.saves = log.saves + 1 end)
  stub_out(Config, "load", function() return Config.new() end)
  stub_out(Apply, "installed", function()
    return { { name = "VST3: Pro-Q 3 (FabFilter)" },
             { name = "VST: ReaComp (Cockos)" },
             { name = "JS: utility/volume" } }
  end)
  stub_out(Apply, "toggle_chains", function()
    log.chain = (log.chain or 0) + 1
    if o.chain then return o.chain() end
    return "shown", 2
  end)
  stub_out(Apply, "close_chains", function()
    log.shut = (log.shut or 0) + 1
    if o.shut then return o.shut() end
    return 3
  end)
  stub_out(Apply, "insert", function(name)
    log.inserts[#log.inserts + 1] = name
    if o.insert then return o.insert(name) end
    return 1, nil
  end)

  local ok, err = pcall(function()
    local ST, cfg = UI._init(stub, dir, o.have_js ~= false)
    if prepare then prepare(ST, cfg) end
  end)
  local ST, cfg = nil, nil
  if ok then
    ST, cfg = UI._state(), UI._cfg()
    -- o.frames > 1 renders the same frame again with the keys still down: a key
    -- that fires twice, as one that auto-repeats would.
    for _ = 1, o.frames or 1 do
      ok, err = UI._frame()
      if not ok then break end
    end
  end

  for i = #saved, 1, -1 do
    local s = saved[i]
    s[1][s[2]] = s[3]
  end

  return ok, err, log, ST, cfg
end

return M
