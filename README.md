# Label Workshop

A standalone macOS app for designing and printing food labels on the **Phomemo M110** label printer:
a library of ready-made spice and kitchen labels that you can rearrange and extend, a label editor, and
direct printing over Bluetooth or USB. No cloud, no account.

The app is built for the M110 (203 dpi, 48 mm print head). It talks to the printer directly, so no driver
is needed. Current version: 1.3.

## Install

Download `LabelWorkshop.zip` from the latest release, unzip it and move `Label Workshop.app` to Applications.
Requires an Apple Silicon Mac with macOS 13 or later.

The app is not signed by a registered Apple developer, so macOS blocks it the first time. Either run

```bash
xattr -dr com.apple.quarantine "/Applications/Label Workshop.app"
```

or open System Settings → Privacy & Security and choose "Open Anyway". The first print over Bluetooth
asks for Bluetooth access.

## Build from source

```bash
./scripts/build_app.sh          # creates "build/Label Workshop.app"
open "build/Label Workshop.app"
```

Only the Xcode Command Line Tools are needed (Swift 5.9+).

## How it works

The window has three tabs, in the order you normally use them. The tab decides what the whole window shows.

### Print Queue – choose what to print

- **Library (left):** categories of labels. The app starts with 132 spice labels in twelve categories
  (by type – salt and pepper, basics, herbs, seeds and whole spices, hot, sweet and baking, blends – and
  by cuisine – Mexican and Tex-Mex, American, Italian and Mediterranean, Asian, Indian), 26 general
  templates (kitchen, home, office, shop, health) and an empty "My Labels". This is only starting content:
  right-click a label to rename, duplicate, move or delete it; use the `…` button on a category to rename
  or delete it, and the `…` button at the top to add a category, collapse or expand all, or
  **Restore Defaults…** (brings the built-in categories and labels back; your own labels and categories
  are kept). Click a category title to collapse or expand it; the state is remembered.
- **Filter (under the search field):** **Style** (Classic / Curved Text / Banner / Text Only), **Label
  language** (Norsk / English / Both) and **Size**, each with an "All" choice, and a **Clear** button.
  Every built-in spice label exists in every combination; the filter decides which one is shown and
  selected. With "All" the built-in labels are Classic, in the language of the app, on round Ø 40 mm.
  The line under the filter says which variant that is. Your own saved labels are shown only when they
  match (a label without a style or language matches any – set them in Design; the size always applies), and the line says how
  many are hidden. Templates are drawn at the size of the filter.
- **Click = select for printing.** A click on a label selects it (click again to deselect). Selected
  labels get a frame and show their quantity. The selection remembers the variant: change the filter and
  click the same spice again to print it in two styles or sizes.
- **Edit is a separate action:** double-click a label, press **Edit** on a selected label, or right-click →
  "Edit in Design". **Edit a Copy** (right-click, or on a selected label) opens a copy that is saved as
  a new label, so the original cannot be changed by accident.
- **To Print (right):** the selected labels grouped by the paper they need, each group with its size and
  count and a **Print This Paper…** button; each label with a larger preview, its variant, a `− n +`
  quantity and a remove button. **Print…** prints everything: one paper at a time, and between two papers
  the app asks you to load the next one (**Continue** or **Stop Here**). The print window shows which
  paper it is ("Paper 1 of 3 …") and uses that paper for preview and calibration.
- **Printer (bottom):** the printer model. Only the Phomemo M110 is listed for now; the models are a small
  table in `Model.swift` (`PrinterModel`: name, dots per mm, head width, printable width, Bluetooth name
  hints), which the renderer and the printer search read.

### Design – make or change a label

- **Left:** elements to add – text, curved text, images (dithering), barcodes (Code 128, Code 39, EAN-13,
  EAN-8, UPC-A, ITF, Codabar), QR codes, tables, shapes, date/time, serial numbers – the **Frame** choice,
  37 spice icons, system symbols and spreadsheet data.
- **Frame** is one choice per label: None, Solid, Dashed, Dotted or Double. Choosing replaces the current
  frame; "None" removes it. The ring on the built-in round labels is that frame.
- **Action row above the canvas:** **Open…** (search and browse the library; the copy button on a row
  opens a copy), label name, category, the state ("Built-in label" / "Unsaved changes" / "Saved" /
  "Not saved"), **Save**, **Save as New…**, **Undo**, **Redo**, **Delete Element** and **New Label**.
  Save updates your own label. A built-in label is never changed: saving one, or **Save as New…**, asks
  for a name and a category and adds a label of your own.
- **Style and Label language row:** always there, under the action row. On a label that comes from a
  built-in spice – also after you have saved it as your own – the two pickers draw the layout again; the
  change can be undone, and the app asks first if that would discard changes you made by hand. On any
  other label (new, free design, template) they are the label's own tags: the filter in the Print Queue tab
  matches on them, nothing is drawn again, and "Not set" means the label is shown whatever the filter is.
  The line under the pickers says which of the two applies.
- **New Label** starts a blank label; its arrow offers "From a Food…", which opens the library to start
  from one of its labels.
- **Under the canvas:** the label's dimensions (click to change them), zoom, and **Print…** for the label
  on the canvas (⌘P).
- **Every label has its own dimensions.** The size is shown under the canvas and as the title of the third
  tab; click either to change it.
- **Right:** the properties of the selected element (font, size, spacing, position, rotation, flip, lock …).
  Move and resize with the mouse or arrow keys. **Double-click a text** (curved text too) to type in it on
  the label. The label keeps showing the text exactly as it will be printed – font, size, automatic fit,
  line breaks, white on black, on the curve – with a caret and the selection drawn on top. The text is
  selected at first, so typing replaces it; click or use the arrow keys to place the caret. Return ends
  typing (Shift-Return or Option-Return starts a new line), Esc brings the old text back, a click elsewhere
  ends typing. One typing session is one undo step. While you are not typing, Backspace or Delete removes the
  selected element; a click on the canvas always takes the keyboard away from the text fields first.

### Dimensions – the size of the label in Design

The third tab shows a ruler and the current dimensions ("Ø 40 mm", "60 × 40 mm"). It changes the label that
is open in Design; the label is scaled to fit. New labels start with the dimensions used last.

- **Size:** the sizes the shop sells – round Ø 40 and Ø 50 mm, 40 × 30, 50 × 30, 50 × 50, 40 × 60, 50 × 70
  and the 30 × 45 mm cable label – or **Custom**, where you type width, length and shape.
- **Orientation:** for sizes that are not round or square, choose X × Y or Y × X. The paper stays the
  same; the label is then printed rotated 90° on it (see "Orientation" below).
- **Label type in the printer:** transparent labels (mark on the liner) or white labels (gaps between the
  labels). This is the one shared setting: it applies to all labels and sizes until you change it.
- The middle shows the label at the chosen size and how it lies on the roll.

### Menus

- **File:** New Label (⌘N), Save to Library (⌘S), Save as New Label… (⇧⌘S), Import Label File… (⌘O),
  Export Label File…, Export PNG… (⌘E), Print… (⌘P), Print PDF / Images…, Import Excel / CSV….
  ⌘P prints the label on the canvas when the Design tab is showing, otherwise the labels selected in the
  Print Queue tab.
- **View:** the three tabs (⌘1, ⌘2, ⌘3).
- **Label Workshop → About Label Workshop** shows the version (1.3).

### More

- **Scan:** reads a barcode, QR code or text (OCR) from an image and puts it on the label.
- **Merge fields:** `{{nr}}`, `{{dato}}`, `{{dato+30}}` (date offset), `{{tid}}` … and columns from an
  imported **Excel/CSV** file (`{{name}}`); one label is printed per row.
- **PDF and images:** "Print PDF / Images…" turns each page into a label.
- **Print window:** preview of the label on its backing paper, printer choice, copies, serial start,
  density, speed, fine adjustment per paper size, 180° rotation, mirror printing, calibration test print,
  export to PNG or raw printer data.

## Where things are stored

- `~/Library/Application Support/LabelWorkshop/library.json`: the library – categories, the labels in
  them (a reference to a built-in spice label, a reference to a built-in template, or a design of your
  own, which carries its own dimensions and its style and label language: those of the spice layout
  it was made from, or the tags you set on a free design), which categories are collapsed, and the filter. The first start takes over the labels that
  earlier versions saved in the `Saved` folder next to it (the files are left where they are).
  A library from version 1.2 or earlier is upgraded when it is loaded and the old file is kept next to it
  as `library.v1-backup.json`: the shared style, language and paper become the filter, renamed spices are
  matched by their old names, and new built-in labels are added. Labels you deleted stay deleted, renamed
  and moved ones stay as they are. Later versions add their new built-in labels the same way.
- `~/Library/Application Support/LabelWorkshop/History/`: the last 30 printed labels as `.label` files.
- User defaults (`local.labelworkshop.m110`): print settings, including the dimensions used last, the
  label type and the printer model, and the language choice.

## Orientation

A label size has a design size (how the label is read) and a paper size (how it lies in the printer).
Normally they are the same. With the other orientation the design is, for example, 60 mm wide and 40 mm
high while the paper is still 40 mm wide and 60 mm long in the feed direction. The design is then turned a
quarter turn clockwise into the print raster: its left edge leaves the printer first. Everything that
concerns the print head – fine adjustment per size, the warning for the area the 48 mm head
cannot reach, the preview in the print window – uses the paper width.

## Language

The app follows the system language: Norwegian when the system is Norwegian (nb/no/nn), otherwise
English. Override it in the menu **Label Workshop → Språk / Language** (System / Norsk / English); the choice
applies after restarting the app. In English the label list shows English names, and new labels and
templates get English text. The language printed on a built-in label is a separate choice: the filter in
the Print Queue tab, or the picker in Design.

Norwegian text is the key in the source code; the translations are in
`Resources/en.lproj/Localizable.strings`. `scripts/check_localization.py` (run by the build script) stops
the build if a text has no translation. For screenshots the language can be forced for one run with
`LABELWORKSHOP_LANG=en|nb`.

## The printer

- Bluetooth LE (service `FF00`, write `FF02`, notify `FF03`). Do not pair the printer in System Settings;
  the app finds it itself (it advertises as "M110" or "Q199E…").
- Flow control (verified on an M110 with firmware 2.2.6): after notifications on `FF03` are enabled the
  printer sends `02 lo hi` (packet size, 182 bytes) and `01 n` (number of packets it can accept). Each
  received packet returns `01 01`. Data sent before this, or without waiting for credit, is dropped
  without an error. A finished print is reported with `1a 0f 0c`.
- USB: the printer appears as `/dev/cu.usbmodem…`.
- The print head has 384 dots (48 mm, 203 dpi). On 50 mm wide labels about 1.5 mm along the left edge
  cannot be printed; the preview marks that area in red.

### Calibration

The M110 holds the roll against its right-hand guide, so the app positions every label width from the
right edge of the head. The built-in calibration was measured on 30 December 2026 with clear round
40 mm labels: the label's right edge lies about 0.5 mm beyond the head, and the label starts 1 mm after
the print start. With that built in, the two offset fields in the print window are 0 when the print is
centred; they are only for fine adjustment and are stored per label size.

Tested on paper: clear round 40 mm labels and white 40 × 30 mm labels. Other sizes may need a fine
adjustment of a millimetre or so the first time.

### Clear labels

Clear labels have a grey mark on the backing paper. In the normal gap mode the M110 then feeds every
other job through without printing. Keep the label type **Transparent** in the Dimensions tab for such
labels (it is the default; CLI: `--media blackmark --save-settings`). For ordinary white labels choose
**White** (no height adjustment is needed in that mode).

The printer remembers the paper type. The first job after the type changes is only used to find the
edge of the label: the printer feeds and answers "print complete" after about a second without
printing. Label Workshop notices the early answer and sends that label once more.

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
