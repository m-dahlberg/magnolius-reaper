-- @noindex
-- Plugin Manager -- one colour per category. No `reaper` anywhere.
--
-- A category's tile on the first page and every plugin tile on its own page
-- share a colour, so after pressing 4 the page you land on is visibly "4's".
-- The colours belong to the category's POSITION, not its name: renaming a
-- category must not recolour it, or the colour stops meaning "the thing under
-- numpad 4" -- which is the only reason to have it.
--
-- Nine hues spread round the wheel, each pitched so white tile text stays
-- readable: mid saturation, value held low enough that even the yellow is a
-- dark mustard. (test/headless.lua checks the contrast against white, so a
-- prettier replacement that quietly makes the labels unreadable fails.)
-- Colours are 0xRRGGBBAA, the form ReaImGui takes.

local M = {}

M.COLORS = {
  0xB5484AFF,   -- 1  red
  0xC0722EFF,   -- 2  orange
  0x9C8A1EFF,   -- 3  mustard
  0x4B934BFF,   -- 4  green
  0x2C9488FF,   -- 5  teal
  0x3F7BBAFF,   -- 6  blue
  0x6C60BEFF,   -- 7  indigo
  0xA05AB3FF,   -- 8  purple
  0xB44F7DFF,   -- 9  magenta
}

-- Scales the red, green and blue of a colour, clamped, leaving alpha alone.
function M.shade(col, f)
  local function ch(shift)
    return math.min(255, math.floor(((col >> shift) & 0xFF) * f + 0.5))
  end
  return (ch(24) << 24) | (ch(16) << 16) | (ch(8) << 8) | (col & 0xFF)
end

-- The colour of category c. A number outside 1..9 wraps rather than raising: a
-- hand-edited config must not be able to take the panel down.
function M.base(c)
  local n = #M.COLORS
  return M.COLORS[((math.floor(c) - 1) % n) + 1]
end

-- The three states of a button in category c: resting, hovered, pressed.
function M.states(c)
  local col = M.base(c)
  return col, M.shade(col, 1.18), M.shade(col, 1.4)
end

return M
