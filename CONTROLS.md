# Controls

CircuitVerse adapts to how you play (`src/client/Controllers/Platform.luau`): mouse & keyboard, touch (phones,
tablets), gamepad (Xbox, PlayStation, PC controllers) and VR. Every action has an on-screen button; keys and
controller buttons are shortcuts. On small screens (under 1100 × 600) the breadboard fills the window and the parts
list and instruments open as drawers (**☰ Parts**, **Meters ▸**).

## World
| Action | Mouse & keyboard | Touch | Gamepad | VR |
|---|---|---|---|---|
| Move / look | WASD / mouse | thumbstick / drag | left / right stick | headset + controllers |
| Open the workstation or terminal you face | **E** | tap the prompt | **X** (prompt) | prompt button |
| Menus (dock on the left) | click | tap | **Select / View** to enter UI navigation, d-pad, **A** | laser pointer |
| Close the top window | ✕ | ✕ | **B** | ✕ |

When a window opens with a gamepad, the first button inside it is selected.

## Breadboard editor
| Action | Mouse & keyboard | Touch | Gamepad |
|---|---|---|---|
| Place a part | click it in the parts list, then a hole (green = fits) | pick it, **tap a hole to preview, tap again to place** | pick it (**A**), move to a hole (d-pad: preview shows), **A** |
| Rotate | **R** / ⟳ Rotate | ⟳ Rotate | **Y** |
| Wire | **W** / Wire: start point, then end point | same, with taps | same, with **A** |
| Select tool | **Q** / **Esc** / Select | Select | Select |
| Delete selected / delete tool | **X** / **Del** | Delete | **X** |
| Zoom the board | − / + | − / + (starts at 160%) and drag to pan | **L1** / **R1** |
| Connectivity + voltage of a hole | hover it | tap it | select it |
| Probe | multimeter V / A / Ω / continuity: red point, then black point | | |
| Inspector | hold buttons (works with mouse, finger or **A**), flip switches, change values, sensor environment | | |

## Blocks (embedded benches and the Volta Pi)
Tap / click a block on the left to add it where the purple bar is (**＋ put new blocks here** moves it: into
"when the board starts", "forever", or inside an *if* / *repeat*). Tap a value to change it (pins and numbers are
text boxes, HIGH / LOW and modes cycle). ▲ ▼ move a block, ✕ removes it. **▶ Upload & Run** runs it; the Code tab
shows the CLite the blocks wrote. On the Pi the blocks write `blocks.py` (Editor tab) and run it with
`python blocks.py` in the terminal.

## Code IDE
Verify, Upload & Run, Stop, Step, Continue; tap / click the line-number gutter for breakpoints; Templates cycles
starters. Touch and console bring up the platform keyboard in the editor.

## Soldering
| Mouse & keyboard | Touch | Gamepad |
|---|---|---|
| hold the mouse on a pad; **F** / **Space** feeds | hold a pad with one finger; tap **Feed solder** with another | select a pad, hold **R2**; **X** feeds; **Y** rotates |

Release inside the green band. Inspect, Wick, Remove part, Clean tip, Test board.

## Logic designer
Click / tap an output port then an input port to connect; drag blocks with the mouse or a finger; click / tap /
**A** on INPUT blocks to toggle; Delete mode removes.

## PCB editor
Place (**R**, **Y** or ⟳ Rotate), Route (two clicks), Via, Erase, Layer toggle, Run DRC, Manufacture.
