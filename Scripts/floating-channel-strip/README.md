# Floating Channel Strip

Floats one plugin, the channel strip you keep on every track, at a fixed place on
the screen, and moves it along with the track selection.

Bind the action to a key. **Press it to start, press it again to stop.** While it
runs, selecting another track floats that track's copy of the plugin in the same
spot, and closes the previous one. Stopping closes the window and takes the
toolbar button's light with it.

- Several tracks selected: the **first** one (topmost) is used.
- Several copies of the plugin on that track: the **first** one in the chain.
- The master track counts when it is the first selected.
- A track without the plugin, or no selection: no window.
- Close the window by hand and it stays closed until the selection changes.

## Settings

At the top of `Magnolius_FloatingChannelStrip.lua`:

| Setting | Meaning |
| --- | --- |
| `PLUGIN_NAME` | Part of the name as shown in the FX chain. Case is ignored; `"channel eq"` finds `JS: Channel EQ (Magnolius)`. A renamed instance is also found by the plugin's own name. |
| `WINDOW_X`, `WINDOW_Y` | Top-left corner of the window in screen pixels from the primary monitor's top-left; negative for a monitor left of or above it. `nil` leaves the window where REAPER puts it. |

## Install

```bash
ln -sfn "$PWD" ~/.config/REAPER/Scripts/FloatingChannelStrip
```

Then Actions → Show action list → New action → Load ReaScript →
`FloatingChannelStrip/Magnolius_FloatingChannelStrip.lua`, and assign a shortcut.
Through ReaPack a settings edit is overwritten by the next update; keep a copy of
your two lines.

Positioning needs the **js_ReaScriptAPI** extension (ReaTeam Extensions). Without
it the plugin still floats, wherever REAPER puts it, and the script says so once.

## How the toggle works

The script calls `reaper.set_action_options(1)`: running an already-running
script terminates the running one without a prompt, and does not start another.
Measured on REAPER 7.75: start, then `atexit`, then a third launch starts afresh.

## Layout

| File | Role |
| --- | --- |
| `Magnolius_FloatingChannelStrip.lua` | settings, toggle, the defer loop |
| `fcs/strip.lua` | **the only file that touches the project**: matching, selection following, placing |

## Tests

```bash
python3 tools/run_tests.py          # headless + verify, inside the running REAPER
```

| Suite | Covers | Cannot cover |
| --- | --- | --- |
| `test/headless.lua` | name matching, first track, first copy, following the selection, closing, placing, not fighting a hand-closed or dragged window, a deleted track, a reordered chain, against a fake `reaper` | that REAPER answers like the fake |
| `test/verify_in_reaper.lua` | the same against three fixture tracks at the end of the open project (removed afterwards; selection restored): real floating windows, first-selected ordering, and that the window lands at the configured position | the action toggle and toolbar light (needs a registered action); multi-monitor layouts |

## Known limits

- REAPER applies a window move slightly after the call; the script re-places the
  window for about 0.4 s after it opens, then leaves it alone so you can drag it.
- Only normal track FX are searched, not input FX or take FX.
