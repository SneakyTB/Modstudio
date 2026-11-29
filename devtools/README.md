# Mod Studio dev tools

In-game probes and tests used to work out how Toribash's mod maker really
behaves. None of this ships: the release zip has only `modstudio.lua` and the
`modstudio/` folder.

Copy a `.lua` into `Toribash/data/script/`, open Mod Studio, then run it from
Mod Studio's Console tab (`ls <file>`). Results go to
`data/script/modstudio/<name>_out.txt` (the auto drag test writes to the drag log).

| File | What it finds out |
| --- | --- |
| `modstudio_dragprobe.lua` | How moving / rotating a body part in the mod moves it in the world, on Tori and Uke |
| `modstudio_pivotprobe.lua` | Which joint each body part turns around |
| `modstudio_shareprobe.lua` | Whether Tori and Uke share one fighter (they do) |
| `modstudio_startprobe.lua` | How engageplayerpos / engageplayerrot place the players |
| `modstudio_remote.lua` | Remote control: polls `data/script/modstudio/remote_cmd.txt` (e.g. `add_menu 7`, the trailing number just makes each command new) and logs results and Mod Studio errors to `remote_out.txt` |
| `modstudio_autodrag.lua` | Drives Mod Studio's own gizmo drags on body parts and players, logs where everything lands, undoes it all |
| `modstudio_weldtest*.tbm`, `modstudio_flagtest.tbm` | Test mods for links/welds and object flags (copy to `data/mod/`, load with `/lm`) |

To run a script while nobody is at the PC: add `ls modstudio.lua` and a small
helper that waits for `MS.active` to `Toribash/profile.tbs`, restart the game,
then put `profile.tbs` back (it normally holds two comment lines). Back up
`data/script/modstudio/projects/_autosave.msp` first: closing the game autosaves
the test scene over it. Keyboard input
from automation doesn't reach the game.
