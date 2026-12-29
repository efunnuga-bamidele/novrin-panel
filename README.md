# Novrin Panel

Plan an electrical distribution board on the Mac: the devices, the circuits, the loads and the labels.

> **It plans and labels only.** Its checks do not prove that a board is safe or meets your local rules. A qualified electrician must check the plan and do the work.

- **The board to scale.** Rows of DIN rail in modules of 18 mm, or the North American kind with two columns of numbered spaces. Devices snap to their place, never lie on each other, and free room is shown.
- **Devices** from a list: main switch, breakers with 1 to 4 poles, RCD, RCBO, surge protection, contactor, relay, meter, terminal blocks, blank covers, and your own with their width.
- **Circuits** as a table and on the board; both are the same data.
- **Loads** for each phase, with a diversity factor of yours, and an offer to spread the circuits more evenly. Nothing changes until you accept it.
- **Checks in plain words:** more load than the breaker, no cable size, no breaker, a number used twice, no free space, uneven phases and more. What could not be checked is listed too.
- **Labels in true size:** strips for the devices, a circuit list for the door and warning labels, with a ruler on the page to test your printer.
- **PDF, printing, and lists as CSV** for circuits and parts.
- **Templates:** small flat, house, workshop, solar with inverter and battery. Their loads are invented.

## What it does not know

- **No cable tables.** What a cable may carry depends on how it is laid and on your rules. You type the value for a size or for a circuit, and the app compares it with the breaker. Without a value it says that it did not compare.
- No short-circuit currents, voltage drop, selectivity, neutral or starting currents, and no rules of any country.
- Currents of a phase are added as plain numbers, so the real sum is not higher. All formulas and hand-worked examples are in [docs/design.md](docs/design.md).

## Printing labels

Print at 100 %, without “fit to page”, and measure the ruler before you cut. Many devices are 17.5 mm wide and not 18: measure ten of them and type the width of one.

## Your files

- A board with a file is saved by itself, a few seconds after each change. *Go Back to How It Was Opened* takes that back.
- A board without a file is kept in the app's own folder and comes back after a crash. A crash loses at most a few seconds.
- A new file is written completely before it takes the place of the old one.
- A file that is damaged, or from a newer version, is not opened and not touched. The app says what is wrong.
- When something else has changed the file, the app asks before it saves over it.

The files end in `.npanel` and are readable text. The format is in [docs/design.md](docs/design.md).

## Keys

| Key | Does |
|---|---|
| ⌘1 ⌘2 ⌘3 ⌘4 | board, circuits, loads, print |
| Arrows | move a device to the next free place |
| ↩ or double click | type the name |
| ⌘D and ⌫ | duplicate, delete |
| ⌘⌫ | take off the board, into the tray |
| ⇧⌘N | new circuit |
| ⌘+ ⌘− ⌘0 | zoom in, zoom out, whole board |
| ⌘Z and ⇧⌘Z | undo, redo |

## Limits

- One board in a file. One device is selected at a time. No wiring between the devices; for that there is Novrin Schematic.
- Undo is forgotten when you close the board.
- It has been tried on one Mac with Apple silicon. It has not been tried on Intel, on other Macs, or with a real printer and a real rail yet, and the download is for Apple silicon only.

## Privacy

It never uses the internet and needs no password. Boards that are not in a file yet stay in `~/Library/Application Support/Novrin Panel`.

## Install

Needs macOS 14 or later and Apple silicon. The app is not signed with a paid Apple account, so macOS blocks it the first time. Try to open it once, then choose **Open Anyway** in System Settings, Privacy & Security.

## Build

- `macos/Sources/PanelCore`: board, sums, checks, labels, files and pages, without the window.
- `macos/Sources/NovrinPanel`: the app. It uses `novrin-kit`, which must be in the folder next to this one.

```bash
cd macos && swift test
```

```bash
macos/package.sh
```

The app and the disk image are then in `macos/dist`. The tests work only with invented boards in temporary folders.

For trying things out, in a debug build only:

| Setting | Does |
|---|---|
| `NOVRIN_DATA=<folder>` | keeps unsaved boards there |
| `NOVRIN_DEMO=1` | shows an invented board in a folder of its own |
| `NOVRIN_SNAPSHOT=<file.png>` | draws the window into a file and quits; the scenes are listed in `Demo.swift`, `NOVRIN_SIZE` is `1400x900` or `smallest`, `NOVRIN_LOOK` is `light` or `dark` |
| `NOVRIN_SELFTEST=<empty folder>` | drives the app with invented boards through its canvas, keys, menu, fields and buttons, and ends with code 0 when all was right. Real mouse clicks are not in it |
