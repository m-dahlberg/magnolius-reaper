-- @noindex
-- Plugin Manager -- ignore a key that fires again too soon. No `reaper` anywhere.
--
-- One push of a key sometimes reaches the panel twice. Which key it was decides
-- how it shows:
--
--   *  a toggle, so twice is "open and instantly close" -- it looks like the key
--      did nothing.
--   /  closes everything, so a repeat is invisible.
--   1-9  the page has just changed, so the repeat lands on the OTHER page: an
--      insert goes back to the categories and the repeat reopens the same
--      category; opening a category and then repeating inserts its plugin.
--
-- So every key that acts is gated, each on its own clock -- pressing two
-- different keys close together is untouched, and only the SAME key twice in a
-- short time is dropped.
--
-- The cost is a real double-tap of one digit ("3, 3": open category 3, insert its
-- plugin 3) inside the gap. DIGIT_GAP is the trade: long enough to swallow the
-- repeat, short enough that a deliberate second tap clears it. If a repeat still
-- gets through, raise it; if "3, 3" is being swallowed, lower it.

local M = {}

M.GAP = 0.5          -- * and /: nobody opens and closes an FX chain in half a second
M.DIGIT_GAP = 0.2    -- 1-9

-- `gap` defaults to GAP.
function M.new(gap) return { last = nil, gap = gap or M.GAP } end

-- True if the key may act now; records the time when it does.
function M.pass(g, t)
  if g.last ~= nil and t - g.last < g.gap then return false end
  g.last = t
  return true
end

return M
