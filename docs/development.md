# Development

## Build

```bash
./scripts/build_app.sh          # creates "build/Label Workshop.app"
open "build/Label Workshop.app"
```

Only the Xcode Command Line Tools are needed (Swift 5.9+). The build runs
`scripts/check_localization.py`, which stops when an interface text has no English translation.

## Command line

```bash
BIN="build/Label Workshop.app/Contents/MacOS/LabelWorkshop"
"$BIN" --spice-sheet sheet.png --style arc --size round:50 --mono   # contact sheet of all spice labels
"$BIN" --spice-sheet long.png --long-names --language both --ppm 5  # only the names that need two lines
"$BIN" --spice-sheet part.png --offset 48 --columns 8               # start at the 49th spice
"$BIN" --spice-job Kanel kanel.bin --size round:50                  # raw printer data
"$BIN" --render design.label out.png --mono
"$BIN" --self-test                       # checks without a printer (barcodes read back, byte stream, import …)
"$BIN" --scan 10                         # list the printers this Mac can see
"$BIN" --print-spice Kanel               # print one label on the first M110 found
"$BIN" --print-spice ruler               # ruler pattern for calibration
```

Spice names on the command line are the Norwegian names from `SpiceLibrary.swift`; the English names and
the names used before version 1.3 ("Pepper", "Muskat", "Sumac", "Chili flakes" …) work too, without
regard to case. Any other argument starts the app. `--size` takes
`round:50` or `40x60` (paper width × length); add `--landscape` to turn the design a quarter turn on that
paper. Add `--dry-run` to `--print-spice` to build the job without looking for a printer.

## Localization

Norwegian text is the key in the source code; the translations are in
`Resources/en.lproj/Localizable.strings`. `scripts/check_localization.py` (run by the build script) stops
the build if a text has no translation. For screenshots the language can be forced for one run with
`LABELWORKSHOP_LANG=en|nb`.

## Screenshots without a screen

For unattended screenshots the app can be put in a given state with environment variables.
`LABELWORKSHOP_SNAPSHOT=<prefix>` writes every window to `<prefix>-<n>.png` (and the menus to
`<prefix>-menu.txt`) after `LABELWORKSHOP_SNAPSHOT_DELAY` seconds and quits; while it is set nothing is
stored. Others: `LABELWORKSHOP_LANG=en|nb`, `LABELWORKSHOP_TAB=0|1|2` (Design, Print Queue, dimensions), `LABELWORKSHOP_APPEARANCE=light|dark`,
`LABELWORKSHOP_WINDOW=1220x700`, `LABELWORKSHOP_PAPER=round:50|40x60|…` and `LABELWORKSHOP_LANDSCAPE=1` (dimensions of the label in Design),
`LABELWORKSHOP_FILTER=style=banner,language=english,size=40x60`,
`LABELWORKSHOP_LIBRARY=<file>` (another library file), `LABELWORKSHOP_CLICK="x,y;x,y,2;key:51;shift:36;type:abc"`
(clicks and double-clicks at window points, key codes, typed text) and `LABELWORKSHOP_SHOW=` a
comma-separated list of `queue`, `sizes`, `collapse`, `edit`, `own`, `copy`, `select`, `textedit`, `table`,
`dirty`, `tagged`, `saved`, `save`, `custom`, `longnames`, `print`. A snapshot run also writes `<prefix>-state.txt`:
what is on the canvas, the selection, who has the keyboard, the filter and the print selection.

## Source

`Sources/LabelWorkshop/`: `Model` (printer models, label sizes, document, print settings), `Library`
(categories, labels, filter and variants of the Print Queue tab), `EditorStore` (state shared by the tabs), `Renderer` (drawing and 1-bit raster),
`M110Protocol`, `PrinterManager` (BLE/USB), `SpiceIcons`/`SpiceLibrary` (artwork and templates),
`Localization`; `PrintTabView`, `DesignTabView`, `DimensionsTabView`, `PrintSheet` and the rest are the
SwiftUI interface.
