# The printer

- Bluetooth LE (service `FF00`, write `FF02`, notify `FF03`). Do not pair the printer in System Settings;
  the app finds it itself (it advertises as "M110" or a name starting with "Q199").
- Flow control (verified on an M110 with firmware 2.2.6): after notifications on `FF03` are enabled the
  printer sends `02 lo hi` (packet size, 182 bytes) and `01 n` (number of packets it can accept). Each
  received packet returns `01 01`. Data sent before this, or without waiting for credit, is dropped
  without an error. A finished print is reported with `1a 0f 0c`.
- USB: the printer appears as `/dev/cu.usbmodem…`.
- The print head has 384 dots (48 mm, 203 dpi); rows wider than that are ignored by the printer.
  On 50 mm wide labels 1.5 mm along each edge is left blank (the head cannot reach the left strip;
  the right one is left out to match).
- The round "Ø 50 mm" labels are a 48 mm circle on a 50 × 50 mm sheet. The app treats them as that:
  the design is 48 mm, and just under 0.4 mm along the left and right edge of the circle is left blank.

### Calibration

The M110 holds the roll against its right-hand guide, so the app positions every label width from the
right edge of the head. The built-in calibration was measured with clear round
40 mm labels: the label's right edge lies about 0.5 mm beyond the head, and the label starts 1 mm after
the print start. 50 mm wide paper lies an eighth of a millimetre further right (ruler print and printed label, round 50 mm). With that built in, the two offset fields in the print window are 0 when the print is
centred; they are only for fine adjustment and are stored per label size.

Tested on paper: clear round 40 mm labels, white 40 × 30 mm labels and round 50 mm labels. Other sizes may need a fine
adjustment of a millimetre or so the first time.

### Clear labels

Clear labels have a grey mark on the backing paper. In the normal gap mode the M110 then feeds every
other job through without printing. Keep the label type **Transparent** in the Dimensions tab for such
labels (it is the default; CLI: `--media blackmark --save-settings`). For ordinary white labels choose
**White** (no height adjustment is needed in that mode).

The printer remembers the paper type. The first job after the type changes is only used to find the
edge of the label: the printer feeds and answers "print complete" after about a second without
printing. Label Workshop notices the early answer and sends that label once more.

## Print job

Everything below was observed on an M110 whose serial number starts with Q199 (firmware 2.2.6).

| Bytes | Meaning |
|---|---|
| `1b 40` | reset; clears what an interrupted job left behind |
| `1b 4e 0d s` | speed, 1–5 |
| `1b 4e 04 d` | density, 1–15 |
| `1f 11 t` | paper type: `0a` labels with gaps, `0b` continuous, `26` black mark |
| `1d 76 30 00 wL wH hL hH` + data | one raster block for the whole label, 1 bit per dot, most significant bit first |
| `1f f0 05 00 1f f0 03 00` | end of job |

Status queries and replies (`1a <type> <value>`):

| Query | Reply | Meaning |
|---|---|---|
| `1f 11 08` | `1a 04 v` | battery in percent (`a1`–`a3`: low) |
| `1f 11 11` | `1a 06 v` | `88` out of paper, `89` paper present |
| `1f 11 12` | `1a 05 v` | `98` cover closed, `99` open |
| `1f 11 13` | `1a 03 v` | `a8` normal, `a9` too hot |
| `1f 11 07` | `1a 07 a b c` | firmware a.b.c |
| `1f 11 19` | `1a 0c t` | stored paper type |
| – | `1a 0f 0c` | print complete |

The printer does not report the label size that is loaded, and it does not report charging.
