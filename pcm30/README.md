# The PCM 3.0's own values

`settings.txt` lists every place where this fork only sets another value in a file of
upstream's: screen size, touch, driving side, camera picture, what is sent to the MCU.
The branch always has our values in place. New functions (touch, layouts, Android Auto) are
normal commits, not in here.

The name phones are shown is one of these values: `carName` in `carplay-config.sh`, and
`LIVI_CAR_MAKE` and `LIVI_CAR_MODEL` in `openp2000-carplay`. Use your own car's.

`python3 -I pcm30/settings.py check` tells whether all of them are in place.

## Your own pictures, icons and font

Put them in `pcm30/assets/` and build. Git ignores that folder. What is not in it is the public
version's, so one file alone is enough; without the folder everything is.

| File | Size | What it replaces |
| --- | --- | --- |
| `splash.png` | 400x240 | the start picture, OpenP2000's ring and name. It is reduced to 256 colours |
| `home-summer.png` and `home-winter.png` | 400x186 | the generic car on Home. Settings > Car > Tyres chooses between the two, winter until then. For one picture without a choice, use it twice. Leave the top 36 pixels dark: the clock and the connection symbols lie on them |
| `*.ttf` | – | Roboto. One family, a file for each weight, under any names |
| `theme.conf` | – | the font's weights, see below |
| `icons/NAME.svg` | 24x24 | single icons, see below |
| `carplay.png` and `android-auto.png` | 60x60 | the plain symbols on Home's bar and on the pages without a phone |
| `carplay-icon-120.png`, `-180` and `-256` | 120x120, 180x180, 256x256 | the ring on CarPlay's button back to the car. CarPlay wants 8-bit RGBA, every pixel opaque, under 24 KB each |

Files joined by "and" go together: the build stops if one of them is missing. It also stops at a wrong
size and at a name that is not in this list, and says which file it is. The build information lists what
came from the public version.

**Font weights.** `theme.conf` needs only the lines that differ from these:

```ini
# running text, the rows of a list
font-weight-text=400
# the top row, buttons, the bar on Home
font-weight-strong=500
# titles, the selected row
font-weight-bold=700
```

Values go from 100 (thin) to 900 (black). A weight the font does not have becomes its nearest.

**Icons.** SVGs with `viewBox="0 0 24 24"` in one colour; the interface gives them its own.

| Where | Names |
| --- | --- |
| Home's bar | `logo-android-auto` and `logo-apple-carplay` (both, or neither is used there), `music-note`, `configurate` |
| Top row | `home`, `arrow-head-left`, `arrow-head-up`, `arrow-head-down`, `mobile-status` (a phone, drawn for 18 pixels), `bluetooth`, `usb` |
| Lists | `arrow-head-right`, `check`, `delete`, `external` |
| Player | `skip-backward`, `play`, `pause`, `skip-forward` |
| Phone settings | `mobile`, `android`, `logo-apple-carplay`, `refresh`, `theme`, `volume-up`, `north-arrow`, `microphone`, `phone`, `steering-wheel` |
| Car | `coupe`, `return`, `camera`, `switch`, `stopwatch`, `view`, `road`, `radar`, `tire` |
| Audio, System | `adjust`, `information`, `wifi`, `lock`, `globe`, `trigger-finger`, `reset` |

One icon can appear in more places than its row says. `LOCAL_ICONS` and `BAR_ICONS` in LIVI's
`livi-ui/build.rs` say exactly which one stands for which. Media sources, folders, films, shuffle, repeat
and favourites have no name here yet.

**A new kind of file** needs a line in `pcm30/assets.py` and a place in LIVI's `livi-ui/build.rs`.

**Rights.** Logos, car makers' fonts and icons, and pictures made from other people's work usually belong
to someone. Never push them, and never publish an image built with them.

## The pictures in the README

`pcm30/images/` holds pictures of the interface for the public README, so they must show no logos. Make
them with a clone of `livi/` that has no `ui/assets/local/`:
`openp2000_simulator --width 400 --height 240 --output DIR --check`. In use, from the test's names:
`home`, `phones-list` (phones), `compact-tile-1` (carplay), `artwork-media` (media), `settings`,
`dsp-eq-sent` (equalizer), `reverse-no-sensors-left` (reverse), `touch-cross-1` (touch-calibration),
`setup-welcome` (first-start), `media-menu-sources` (sources), `media-usb-browser` (usb),
`settings-carplay` (phone-settings).

## Taking over upstream's changes

```sh
git fetch upstream
git switch -c pcm30-sync-VERSION pcm30
python3 -I pcm30/settings.py out && git commit -sam "PCM 3.0 values out"
git merge upstream/main
python3 -I pcm30/settings.py in && git commit -sam "PCM 3.0 values in"
```

- `in` writes nothing if upstream changed one of the places, and names it. Read what changed and
  update that block in `settings.txt`. The kernel fingerprint `BASE` stops there every time.
- A new place with upstream's value is not found by itself. Search the merge for `1280`, `480`,
  `848`, `5120` and `knob`, and add a block.
- Upstream's LIVI patches come first, ours are 0501 and up. If upstream has new ones, apply them
  in `livi/` on top of upstream's last patch, cherry-pick our commits onto that and write ours again.
- Then a full build. It stops at the first kernel and names the new `BASE`: put it into `settings.txt`
  (ours) and `install/build.sh`, commit, build again.
- `BASE` also changes with every kernel patch and with `rootfs/outer/carplay-config.sh`, which is in
  the kernel image.
- `README.md` is ours: if the merge stops there, keep ours (`git checkout --ours README.md`) and look
  at what upstream changed.
