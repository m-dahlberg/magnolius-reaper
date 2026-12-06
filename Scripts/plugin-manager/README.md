# Plugin Manager

Nine named plugin categories of nine plugins each, on a small popup panel you
drive from the numpad.

Numpad + opens the panel. Numpad 1–9 opens a category; numpad 1–9 again inserts
that plugin on every selected track, at the end of its FX chain, and the panel
returns to the categories. Numpad 0 goes back a page. Numpad + closes it.

Both pages are a 3×3 grid laid out like the numpad itself (7 8 9 on top, 1 2 3
at the bottom), so the cell you want is under the key you press. The panel keeps
keyboard focus while it is open, so the numpad keeps working after you click a
track in REAPER.

Every tile shows its number in the upper-left corner and its name centred. On a
plugin tile the format (VST3, JS, CLAP…) sits dimly in the upper-right corner and
the vendor is left to the tooltip. A name too long for one line wraps at a space
onto a second; past that it is clipped, and the tooltip shows it in full.

Every category has its own colour, and the plugin tiles on its page share it, so
the page you land on is visibly the one you pressed. The colour belongs to the
category's position, not its name: renaming does not recolour it.

The slots are **global**, not per project: a plugin is installed on the
machine, so a slot means the same thing in every session. (Track Manager's
slots are per project because a track called "drums" only exists in one.)

## Install

```bash
ln -sfn "$PWD" ~/.config/REAPER/Scripts/PluginManager
```

Then Actions → Show action list → New action → Load ReaScript → pick
`Magnolius_PluginManager.lua` inside the symlink, and **bind numpad + to that
action**. The same key then opens and closes the panel. Needs
[ReaImGui](https://github.com/cfillion/reaimgui); [js_ReaScriptAPI](https://github.com/juliansader/ReaExtensions)
is optional and only needed for Keep focus.

**To open the panel from inside an FX chain window or a plugin window**, add a
second shortcut with a modifier to the same action (Actions → select the
action → Add…, then press e.g. Ctrl + numpad +). Plain numpad + does not reach
the action list from those windows; keys with a modifier are the ones REAPER is
expected to pass on, but check it on your setup. The panel closes on the same
chord, since it reacts to numpad + whatever modifiers are held.

## Use

| Key | Categories page | Plugins page |
| --- | --- | --- |
| Numpad 1–9 | open that category | insert that plugin, back to categories |
| Numpad 0 | – | back to categories |
| Numpad * | open / close the FX chain window of the selected tracks | (same) |
| Numpad / | close every FX chain window | (same) |
| Numpad + | close the panel | close the panel |

One push of a key sometimes reaches the panel twice, so every key that acts
ignores its own repeat for a moment: `*` and `/` for half a second, each digit
for 0.2 s. Without it a doubled `*` opens and instantly closes the chain, and a
doubled digit lands on the page the first one just opened: insert plugin 3, back
to the categories, and the repeat reopens category 3. Different keys are not
held up by each other. The price is a deliberate "3, 3" inside 0.2 s; the gaps
are `GAP` and `DIGIT_GAP` in `pm/gate.lua` if you need to tune them.

`*` closes the chains of all selected tracks if any of them is open, and opens
them all otherwise. `/` reaches every chain in the project: tracks, the master,
input FX and take FX. Floating plugin windows are left alone. A chain window
takes keyboard focus when it opens; Keep focus (below) hands it back.

### Filling the slots

Tick **Edit**. The window widens to two columns: the nine slots on the left, and
on the right a list of every plugin REAPER knows (VST, VST3, CLAP, JSFX…) with a
search box. Several words must all match: `fab eq`. Category names become text
boxes; click a category's number to open it.

Drag a plugin onto a slot, or click it and then click the slot. The narrow `x`
beside a slot clears it. Number keys do not insert while Edit is on, so a stray
press while you are arranging cannot put a plugin on a track.

A slot stores the string REAPER itself uses (`VST3: Pro-Q 3 (FabFilter)`), so
if the same plugin is installed as VST and VST3, the slot remembers which.

## Layout

| File | Role |
| --- | --- |
| `Magnolius_PluginManager.lua` | entry; opens the panel, or asks an open one to close |
| `pm/config.lua` | nine categories × nine slots, global ExtState. Pure |
| `pm/fxlist.lua` | plugin-name display and the search. Pure |
| `pm/apply.lua` | **the only file that touches the project**: installed list, insert, open/close FX chains |
| `pm/instance.lua` | heartbeat and close request, so one key toggles |
| `pm/focus.lua` | when to take keyboard focus back. Pure |
| `pm/tile.lua` | wraps a name onto two lines. Pure |
| `pm/palette.lua` | the nine category colours. Pure |
| `pm/gate.lua` | ignores a key that fires again too soon. Pure |
| `pm/window.lua` | raises the panel's window, through js_ReaScriptAPI if present |
| `pm/ui.lua` | the panel, with `_init` / `_frame` test hooks |

## Tests

```bash
python3 tools/run_tests.py          # headless + verify, inside the running REAPER
python3 tools/run_panel_test.py     # the panel against the real ReaImGui
```

REAPER has to be open: there is no system Lua here, so REAPER's embedded one
runs the suites, and the runners refuse to start it.

| Suite | Covers | Cannot cover |
| --- | --- | --- |
| `test/headless.lua` | names and search, config round trip, `Apply.insert` and the chain toggles against a fake `reaper`, the toggle's heartbeat, every page and key against a stub ImGui (including drops and click-assign) | that REAPER answers the calls the way the fake does; how anything looks |
| `test/verify_in_reaper.lua` | insert on a real project (two selected tracks, appended at the end, unknown name leaves the chain alone), the chain toggle (`close_chains` is skipped when you have chain windows open, so the suite never shuts one you are using), that names from `EnumInstalledFX` and `TrackFX_GetFXName` are accepted back by `TrackFX_AddByName`. Uses fixture tracks at the end of the project, removed afterwards | the panel |
| `test/panel_in_reaper.lua` | the panel against real ReaImGui 0.9: every symbol exists, every state draws, stacks balance, with the real installed list | that a drag actually works by mouse |
| `test/drop_spike.lua` | manual probe, see below | – |

## Known limits

- **Keys only arrive while the panel has focus.** ReaImGui receives keys for
  its own window and nothing else. A new panel takes focus by itself. **Keep
  focus** (on by default, bottom of the panel) takes it back 0.3 s after anything
  takes it away: a plugin or chain window opening, a click on a track. It needs
  the **js_ReaScriptAPI** extension; without it the checkbox is replaced by a
  note, and you click the panel to use the keys, as with Track Manager.
  - ReaImGui's own focus request does not work here: under GNOME on Wayland it
    marks the window focused for one frame and the desktop then declines, so
    the title bar just flashes. `pm/window.lua` raises the window through
    js_ReaScriptAPI instead, which the desktop allows.
  - It cannot tell whether REAPER is the active application, so with another
    program in front the panel will try to come forward. Untick it to type into
    REAPER or work in a plugin window with the panel open; the choice is
    remembered.
- **You cannot drag a plugin into a slot from REAPER's own Add FX browser or FX
  chain.** ReaImGui only sees OS file drops and its own payloads, and REAPER's
  drags are neither. `test/drop_spike.lua` is a window you can run to check this
  on your system; the in-panel lists exist because of it.
- Inserting on several selected tracks stops at the first track that fails
  ("not installed"), and the status line says how many got it.
- Mouse drag-and-drop is exercised by hand, not by a suite.
