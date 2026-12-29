# Novrin Panel for Mac: first version

Plans the front of a distribution board, its circuits and its labels.

**It plans and labels only.** Its checks do not prove that a board is safe or meets local rules. A qualified electrician must check the plan and do the work. The app says so in its window, on every page of the PDF and in the README.

Not in this version: wiring diagrams, voltage drop and cable sizes (Novrin Calc has them), short circuits and selectivity, neutral current, two circuits on one breaker, half-size ("tandem") American breakers, several boards in one file, copying between files, pictures of real products, Windows, Linux, web.

## The model

A project has one board, its devices, its circuits, the supply, the limits the user typed, and the title block.

**Board**, one of two kinds:
- **DIN rail:** rows, each with room for a number of modules. A module is 18 mm. Places are counted in half modules of 9 mm. The distance between rails is typed.
- **American:** two columns of numbered spaces, 1 inch (25.4 mm) high; odd numbers left, even numbers right. A device with 2 poles in space 1 takes 1 and 3. There may be a place for the main breaker above the columns.

Widths, the pitch of rails and spaces are to scale. The height of a device (85 mm) and the size of the enclosure around it are only a usual picture.

**Device:** kind, poles, width, rating, curve, leakage current and type of an RCD, name, text, order number, place. A device without a place lies in the tray "Not on the board"; it is never thrown away by itself.

**Circuit:** number, name, room, its breaker, phase, cable, load, power factor, own diversity factor, RCD, notes, and what it is: a *load*, a *supply* that feeds the board (inverter, generator), or a *DC* circuit.

- Rating, curve and poles belong to the breaker, and are kept only there. The table shows and changes the breaker's values.
- A breaker has at most one circuit. A circuit may have no breaker; the checks say so.
- Deleting a breaker keeps its circuit. Deleting a circuit in the table takes its breaker along, and the app says so. Both can be undone.
- In an American board the number and the phase of a circuit follow from the space of its breaker: rows take L1, L2 (L3) in turn. They cannot be typed there. Without a place there is neither. An own device takes at least one space for each pole.
- On a DIN rail the user chooses the phase, because it depends on the busbar. When the supply changes from one phase to more, every phase must be chosen again; nothing is guessed.

**Must always hold** (`Project.problem`): every device inside the board and on no other; ids used once; each reference points at something that is there and is of the right kind; one circuit for a breaker; all numbers finite and in range. Every edit and every file goes through this one test. An edit that breaks it is refused, and the project stays as it was.

A device snaps to whole modules or to the edge of its neighbour, whichever is nearer, and only where it fits. When the board is made smaller or of the other kind, devices that fit stay; the others go to the first free place, or to the tray, and the app says how many.

## Sums

U is typed twice: line to neutral (Uₙ) and line to line (Uₗ). The load is typed as W, kW, VA, kVA or A.

| Circuit | Current from W | from VA |
|---|---|---|
| one line and neutral | P / (Uₙ · pf) | S / Uₙ |
| two lines | P / (Uₗ · pf) | S / Uₗ |
| three lines | P / (√3 · Uₗ · pf) | S / (√3 · Uₗ) |
| DC | P / U of the circuit | the same |

- **Power factor:** the circuit's own, or else the one of the project. The project's starts at 0.8, the cautious value Novrin Calc uses for an unknown one (`novrin-toolbox/docs/calc.md`, "Loads").
- **For each line:** the currents of all load circuits on it are added as plain numbers. That is never less than the real current, because currents with different angles partly cancel. A circuit with two or three lines counts with its full current in each. Its watts are shared evenly among its lines.
- **With diversity:** each current and power times the circuit's own factor, or else the project's (1 to 100 %, typed; it starts at 100 %). The result is never less than the largest single circuit, which can run alone at full load (same rule as in Calc).
- **Unevenness:** (highest − lowest) / highest, of the sums of the lines with the factors, without the rule about the largest circuit. The limit for a warning is typed and starts at 30 %. That is this app's own starting value, not a rule from a standard.
- **Not in the sums, and said beside them:** circuits without a load, without a phase, supplies, DC circuits. A load typed in A without a phase has no known power.
- Currents are shown rounded up, to a tenth of an ampere, and watts to a whole watt. All comparisons use the full numbers.
- Not worked out: the neutral, harmonics, starting currents, what an inverter gives back.

**Worked by hand (the tests use these):**

1. One phase, 230 V: 2300 W at pf 1 → 10 A. 1840 W at 0.8 → 10 A. Sum 20 A and 4140 W. Factor 60 %: 12 A, 2484 W. Factor 40 %: 8 A would be less than the largest one, so 10 A.
2. Three phases, 230/400 V: 11 kW, pf 1 → 11000 / (1.7320508 · 400) = 15.877 A in each line. With 2300 W on L1 and 1150 W on L2: 25.877, 20.877, 15.877 A. Unevenness 10 / 25.877 = 38.6 %.
3. American, 120/240 V: 4800 W between two lines → 20 A in both. 1200 W on L1 → 10 A. L1 30 A, L2 20 A, 6000 W.

**Spreading circuits.** Units are single-line load circuits. Circuits behind one 2-pole RCD move together, since they share its line. From the plan as it is, the app takes the single change or swap that evens out the lines most (the smallest sum of squares of the line currents), again and again, until none helps by at least a thousandth. No step raises the highest line or lowers the lowest one. An RCD never gets more than its rating by the offer; if it would, the circuits behind it stay where they are. In an American board a change is two one-pole breakers changing places, or one going to a free space. The app shows the list of changes with before and after; nothing changes until the user accepts, and it is one step for undo. Which phase a breaker gets in a real DIN board depends on its busbar.

## Checks

| Finding | Kind |
|---|---|
| The load is more than the breaker's rating | mistake |
| A circuit has no breaker | mistake |
| A device is not on the board, no free space for it | mistake |
| Two circuits with one number | mistake |
| The breaker's rating is more than the cable's allowed current (typed by the user) | mistake |
| The breaker has fewer poles than the circuit has lines; three poles in a board with two lines | mistake |
| Loads behind an RCD, or behind the only main switch, are more than its rating | mistake |
| Circuits of different lines behind a 2-pole RCD; circuits on more lines than the only main switch has poles | mistake |
| No cable size, no load, no phase, no rating, no number, no name, DC load without voltage | look |
| No RCD or RCBO for a load circuit; an RCD or RCBO without its leakage current | look |
| Phases unevenly loaded, over the typed limit | look |
| The two voltages do not fit together (√3 for three phases, 2 for two lines, more than 5 % off) | look |
| A breaker with three or four poles on a rail whose circuit has fewer than three phases | look |
| No main switch; no free space left; a text or warning that does not fit on its label, or a number too long to read there; two devices with one name | look |
| A supply circuit, or a second main switch, without a warning label that mentions a second supply | look |
| Cable not compared with its breaker, because no allowed current was typed; more than one main switch, so none was compared with the load; supply and DC circuits left out when an RCD or the main switch was compared; breaker without a circuit; RCD that protects nothing | to know |

What cannot be checked is always a finding of its own, so an empty list never hides a gap. An empty list says "Nothing found by these checks", never "all right". With one entry "to know" the heading counts it and does not say that nothing was found.

**Cable against breaker.** There is no built-in table. The user types the allowed current for a cable size once for the project, or for one circuit. The value must be for the way the cable is laid. A cable with neither is reported as not compared.

## Labels

- **Device strips:** one strip for each row, every field exactly as wide as its device: modules × module width. The module width for labels is typed (17 to 18.5 mm, starts at 18), because many makers' devices are a little narrower and the difference adds up. Free space is an empty field. A row longer than the paper is cut between two devices. For an American board: fields of 25.4 mm height, one column for each side, and one field for a main breaker above them.
- **Circuit list for the door:** number, name, room, breaker, RCD, phase, for every circuit, also those without a breaker.
- **Warning labels:** the app's own words, or the user's, in a typed size.
- Every label page has a 100 mm ruler along and a 50 mm ruler down. Label pages are printed without scaling.
- A text is made smaller until it fits, to 4.5 points; then it ends with "…" and a check says so. A number is never shortened.

## File

`.npanel`, UTF-8 JSON, one line for each device and circuit.

```json
{
  "format": "novrin-panel",
  "version": 1,
  "titleBlock": {"title": "Holiday flat", "number": "DB-1", "place": "", "company": "", "drawnBy": "", "checkedBy": "", "date": "2026-12-29", "revision": "A"},
  "supply": {"system": "three", "lineToNeutral": 230, "lineToLine": 400, "powerFactor": 0.8, "diversity": 1, "unevenLimit": 0.3},
  "board": {"kind": "rail", "rows": 2, "modules": 12, "pitch": 125},
  "labels": {"moduleWidth": 18, "height": 12, "spaceWidth": 60, "warningWidth": 100, "warningHeight": 40, "warnings": ["Danger: electricity."]},
  "cables": [{"size": "2.5 mm²", "allowed": 20}],
  "devices": [
    {"id": 1, "kind": "breaker", "poles": 1, "width": 2, "rating": 16, "curve": "B", "name": "F1", "row": 0, "at": 4}
  ],
  "circuits": [
    {"id": 2, "number": "1", "name": "Sockets", "room": "Kitchen", "breaker": 1, "lines": ["L1"], "cable": "2.5 mm²", "load": 2000, "unit": "W", "rcd": 7}
  ]
}
```

- `width`, `at`: half modules, from the left. `row`: from the top, 0 first. In an American board (`"kind": "spaces"`, `"spaces": 24`, `"main": true`) a device has `space`, its first number, or `"atMain": true`. Without any of these it is in the tray.
- `system`: `one` (L, N), `two` (L1, L2, N), `three`. `role`: `supply` or `dc`; absent means load. `voltage`: only for `dc`. `diversity`, `powerFactor` and `allowed` of a circuit are its own values.
- `kind` of a device: `main`, `breaker`, `rcd`, `rcbo`, `surge`, `contactor`, `relay`, `meter`, `terminal`, `blank`, `own`.
- `rows`, `modules`, `pitch`, `spaces` and `main` of the board are all written, whatever its kind, so that changing the kind and back loses nothing.
- What is left out is empty, not zero.
- Numbers have at most 15 digits. The JSON reader of macOS changes some longer ones.

**Reading is strict.** A higher version, an unknown word, a wrong value, an overlap: the file is not opened and not touched, and the message says what and where. Limits: 8 MB, 1,500 devices, 1,000 circuits, 300 characters for a text (2,000 for notes), 20 rows of 60 modules, 84 spaces.

## Keeping work safe

The same as Novrin Schematic:

1. Saving writes a new hidden file, flushes it to the disk, reads it back, and swaps the two in one step.
2. The old file is compared with what the app last read or wrote. If something else changed it, nothing is saved over it until the user chooses.
3. A project with a file is saved 2 seconds after a change, at the latest 5 seconds after the first one. Without a file, or when it cannot be written, it is kept in the app's own folder in the same rhythm and comes back after a crash.
4. Quitting saves first; when that fails it says so and stays open.
5. Undo for every change, 200 steps. A field gives its value with every key press, so nothing typed can get lost. Each key press counts from the project as it was before typing: "2" on the way to "24" leaves no marks.
6. A window whose file was deleted asks before it closes.

## Paper and lists

PDF: board (in the largest usual scale that fits, printed on the page), circuits, loads and checks, parts, door list, device strips, warning labels. Each can be printed alone. Every page has the title block and the caution. A4 or US Letter. CSV for circuits and parts: UTF-8 with mark; semicolon and decimal comma where the Mac uses a comma; a text that begins like a formula gets an apostrophe in front.

## Parts of the program

`PanelCore` (no window, tested) and `NovrinPanel` (the app, on NovrinKit and NovrinUI).

| In Core | Does |
|---|---|
| `Project`, `Validity` | plain values and the one test that must always hold |
| `Layout` | free places, snapping, spaces, lines of an American board |
| `Edits`, `Templates` | every change that touches more than one value; the examples |
| `Loads`, `Balance` | sums; the offer to spread circuits |
| `Checks` | the findings |
| `Numbers` | reading and writing numbers, loads and cable sizes |
| `FileFormat`, `Store` | the file; safe saving; recovery |
| `Painter`, `Labels`, `Paper` | the picture for screen and paper; labels; pages |
| `Lists` | parts and circuits as rows, CSV |

`1,500` and `1.500` have two readings and are refused with "Write 1500 or 1.5", because a wrong one would be a thousand times off.

## Window

Left the library: click puts a device in the first free place, dragging puts it where it is dropped. In the middle, one of Board, Circuits, Loads and Print. Right the selected device and circuit, the board with supply and title block, and the checks. The drawing follows the light or dark look of the Mac; lists are on light paper as in the whole family.

`NOVRIN_DATA`, `NOVRIN_DEMO=1`, `NOVRIN_SNAPSHOT` and `NOVRIN_SELFTEST` work in debug builds, with invented boards in folders of their own.

## Later

Two circuits on one breaker, tandem breakers, several boards that feed each other, wiring diagram shared with Schematic, cables from and to Wire, voltage drop with Calc's formulas, products of makers, other systems.
