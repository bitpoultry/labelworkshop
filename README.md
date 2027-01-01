<p align="center">
  <img src="docs/images/icon.png" width="128" alt="Label Workshop icon">
</p>

<h1 align="center">Label Workshop</h1>

<p align="center">
  A native Mac app for designing and printing labels on the <b>Phomemo M110</b>.<br>
  No cloud, no account, no driver.
</p>

<p align="center">
  <img src="docs/images/design.png" width="820" alt="The Design tab with a spice label on the canvas">
</p>

## Why

The M110 is a nice little label printer, but it only comes with a phone app. Label Workshop lets you
design labels on a big screen and print them straight from your Mac over Bluetooth or USB.

It started as a way to label a drawer of spice jars, so it ships with 132 ready-made spice labels.
It works just as well for pantry jars, freezer boxes, cables and shelves.

<p align="center">
  <img src="docs/images/labels.png" width="820" alt="Ready-made spice labels in the banner style">
</p>

## Features

- **Ready-made labels:** 132 spices in sixteen styles, in English, Norwegian or both, plus 26 general
  templates for kitchen, home and office.
- **A real editor:** text that fits itself to the label, curved text, images, icons, frames, tables,
  QR codes and barcodes. Double-click a text and type directly on the label.
- **Print queue:** pick the labels you need, set how many of each, and print them in one go.
- **Your own library:** save designs in your own categories; the built-in labels are just a start.
- **Label sizes:** round 40 and 50 mm, 40 × 30, 50 × 30, 50 × 50, 40 × 60, 50 × 70 and 30 × 45 mm, in
  portrait or landscape, or a size you type in.
- **White and transparent labels**, with the print position calibrated for the printer.
- **Data labels:** serial numbers, dates, "best before" dates and one label per row from Excel or CSV.
- **Private:** everything stays on your Mac.

<p align="center">
  <img src="docs/images/print-queue.png" width="410" alt="The Print Queue tab">
  <img src="docs/images/dimensions.png" width="410" alt="Choosing label size and orientation">
</p>

## Install

1. Download `LabelWorkshop.zip` from the [latest release](../../releases/latest) and unzip it.
2. Move `Label Workshop.app` to Applications.
3. The app is not signed with an Apple developer certificate, so macOS blocks it the first time.
   Open System Settings → Privacy & Security and choose **Open Anyway**, or run:

   ```bash
   xattr -dr com.apple.quarantine "/Applications/Label Workshop.app"
   ```

Requires an Apple Silicon Mac with macOS 13 or later.

## First print

1. Switch the printer on. Do not pair it in System Settings; the app finds it itself.
2. Open a label from the library, or start a new one in **Design**.
3. Choose the label size in the third tab, and whether the roll is white or transparent.
4. Press **Print…** and allow Bluetooth access when macOS asks.

## Good to know

- Built for and tested on the Phomemo M110 (203 dpi, 48 mm print head). Other printers are not supported.
- The print position has been checked on paper with transparent round 40 mm and white 40 × 30 mm labels.
  Other sizes may need a fine adjustment of a millimetre or so the first time; the print window has two
  fields for it.
- The interface is in English and Norwegian.

## More

- [User guide](docs/guide.md): the three tabs, menus, merge fields, where things are stored
- [The printer](docs/printer.md): Bluetooth protocol, print job format, calibration, transparent labels
- [Development](docs/development.md): building from source, command line, localization

```bash
./scripts/build_app.sh    # needs only the Xcode Command Line Tools
```

## License

[MIT](LICENSE)

---

Label Workshop is an independent project. It is not affiliated with or endorsed by Phomemo; product
names are trademarks of their owners.
