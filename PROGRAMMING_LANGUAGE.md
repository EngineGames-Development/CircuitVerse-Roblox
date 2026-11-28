# CLite and PyLite

Both languages are parsed into one AST and run by `Languages/Runtime.luau`, a sandboxed tree-walking interpreter.
User code never becomes Luau; there is no `loadstring`.

## Limits

| Limit | Value |
|---|---|
| Steps per runtime tick | 500 (CLite) / 900 (PyLite) ; ticks run every 5 ms of simulated time |
| Virtual CPU time per step | 2 µs (millis() advances while code runs) |
| Call depth | 64 |
| Heap | 20,000 list/dict elements, arrays ≤ 4,096 |
| Strings | ≤ 2,048 characters |
| Source | ≤ 12,000 characters |

An infinite loop never freezes the game: it just consumes its budget every tick. Hard-limit violations stop the
program with an error that names the line.

## CLite (Arduino-style C)

Supported: `#define NAME value`, typed globals/locals (`int long short byte char bool boolean float double
unsigned String uint8_t …`), `const`, 1-D arrays with initialiser lists, simple `struct`s with value semantics,
functions with recursion and prototypes, `if/else`, `while`, `do/while`, `for`, `switch/case` with
fall-through, `break/continue/return`, all C arithmetic, bitwise, logical, compound-assignment and ternary
operators, `++/--`, C-style casts, C integer division and 32-bit wrap-around.

Not supported: pointers, references, classes, templates, multi-dimensional arrays, `goto`, macros with arguments.
Integers are 32-bit (like ESP32/ARM boards, not 16-bit AVR). Out-of-bounds array access is a runtime error.

Hardware API: see `HardwareAPI.Docs` (shown in the IDE): `pinMode digitalWrite digitalRead analogRead
analogWrite delay delayMicroseconds millis micros Serial.* tone noTone pulseIn servoWrite lcd.* oled.* imu.*
env.* wifi.* map constrain min max abs pow sqrt sin cos random randomSeed bitRead bitSet bitClear`.

## PyLite (Python-style, Volta Pi)

Supported: indentation blocks, `def` (recursion), `if/elif/else`, `while`, `for x in` (range, list, dict,
string, `for k, v in`), `break/continue/pass/return`, `try/except/finally`, `global`, `import x`, `import x as y`,
`from x import *`, lists, dicts, slicing, f-strings with `{expr}` / `{expr:.Nf}`, ternaries, chained comparisons,
`and/or/not`, `in`/`not in`, `**`, `//`, tuple unpacking. Builtins: `print input range len str int float bool
abs round min max sum sorted list enumerate type`. Modules: `gpio time math random imu env lcd oled fs net`.

Not supported: classes, lambdas, generators, decorators, `with`, `*args`. Integers and floats share one number
type (printing `4/2` shows `2`).

## Debugger

Click the gutter to toggle breakpoints, **Step** runs one statement, **Continue** resumes; the Variables panel
lists locals and globals at the paused line.

## OHM-8 assembly

Two-byte instructions, 256 bytes of memory, accumulator `A`, flags Z and C:
`NOP LDA LDI STA ADD SUB ADI AND OR XOR JMP JZ JC OUT IN HLT`, labels, `.byte`, `.org`, comments with `;`.
Programs run on `ohm8_cpu`, an RTL design simulated by VeriLite (fetch / operand / execute FSM).
