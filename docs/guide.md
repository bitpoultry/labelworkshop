# User guide

The window has three tabs. The tab decides what the whole window shows; the app opens in Design.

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

### Print Queue – choose what to print

- **Library (left):** categories of labels. The app starts with 132 spice labels in twelve categories
  (by type – salt and pepper, basics, herbs, seeds and whole spices, hot, sweet and baking, blends – and
  by cuisine – Mexican and Tex-Mex, American, Italian and Mediterranean, Asian, Indian), 26 general
  templates (kitchen, home, office, shop, health) and an empty "My Labels". This is only starting content:
  right-click a label to rename, duplicate, move or delete it; use the `…` button on a category to rename
  or delete it, and the `…` button at the top to add a category, collapse or expand all, or
  **Restore Defaults…** (brings the built-in categories and labels back; your own labels and categories
  are kept). Click a category title to collapse or expand it; the state is remembered.
- **Filter (under the search field):** **Style** (sixteen of them: Classic, Curved Text, Banner, Text Only, Inverted, Stamp, Split, Large Icon,
  Lines, Ribbon, Monogram, Footer Band, Double Ring, Side Stripe, Boxed and Dotted Edge), **Label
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

### Dimensions – the size of the label in Design

The third tab shows a ruler and the current dimensions ("Ø 40 mm", "60 × 40 mm"). It changes the label that
is open in Design; the label is scaled to fit. New labels start with the dimensions used last.

- **Size:** the common M110 label sizes – round Ø 40 and Ø 50 mm, 40 × 30, 50 × 30, 50 × 50, 40 × 60, 50 × 70
  and the 30 × 45 mm cable label – or **Custom**, where you type width, length and shape.
- **Orientation:** for sizes that are not round or square, choose X × Y or Y × X. The paper stays the
  same; the label is then printed rotated 90° on it (see "Orientation" below).
- **Label type in the printer:** transparent labels (mark on the liner) or white labels (gaps between the
  labels). The choice is remembered for each paper size and between launches, and can also be changed
  in the print window.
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
