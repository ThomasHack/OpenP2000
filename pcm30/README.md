# The PCM 3.0's own values

`settings.txt` lists every place where this fork only sets another value in a file of
upstream's: screen size, touch, driving side, camera picture, what is sent to the MCU.
The branch always has our values in place. New functions (touch, layouts, Android Auto) are
normal commits, not in here.

The name phones are shown is one of these values: `carName` in `carplay-config.sh`, and
`LIVI_CAR_MAKE` and `LIVI_CAR_MODEL` in `openp2000-carplay`. Use your own car's.

`python3 -I pcm30/settings.py check` tells whether all of them are in place.

## Our own pictures, icons and font

They lie in `pcm30/assets/`, which Git ignores: they are other companies' trademarks. Never push them,
and never publish an image built with them. The folder is a Git repository of its own, for the
history; a normal `git clean -fdx` leaves it alone.

| File | Size | Where it shows |
| --- | --- | --- |
| `splash.png` | 400x240 | while our system starts (reduced to 256 colours) |
| `carplay.png`, `android-auto.png` | 60x60 | the bar on Home, the pages without a phone |
| `carplay-icon-120.png`, `-180`, `-256` | 120x120, 180x180, 256x256 | in CarPlay on the phone's home screen: the button back to the car, "Porsche PCM". The icon of the My Porsche app (App Store, 2026-12-23), made smaller. CarPlay wants 8-bit RGBA, every pixel opaque, under 24 KB; for that the 256 has slightly fewer shades |
| `home-summer.png`, `home-winter.png` | 400x186 | Home, over the bar, chosen in Settings > Car > Tyres (winter until then): the picture of the car, exactly a quarter of the original's size (1216x608), the car in the middle between top row and bar |
| `*.ttf` (`porsche-next-400`, `-600`, `-700`) | – | the interface's font: one family, a file for each weight, under any names |
| `theme.conf` | – | the font's weights for text, headings and titles; what each line does: LIVI's `livi-ui/ui/assets/theme.conf`, the public values |
| `icons/*.svg` | 24x24 | the icons of the pages and settings; which one stands for which: `LOCAL_ICONS` and `BAR_ICONS` in LIVI's `livi-ui/build.rs`. `android`, `bluetooth`, `logo-android-auto`, `mobile-status` (top row), `music-note` and `usb` are drawn by us in the same style |

The font comes from Porsche's design system (cdn.ui.porsche.com), converted from WOFF2, named
"Porsche Next" and given Roboto-like line spacing. The other icons are from Porsche's set too. The licence covers only software made for Porsche:
private use on the owner's unit, never publish it.

Without the folder the build makes the public version: `branding/bootlogo.png` as the start picture, a
road through mountains on Home, Material icons and Roboto. With it, all files must be there.

Replace a file, commit it in `pcm30/assets/`, build. The build stops if one is missing or has another
size. A new picture needs one line in `pcm30/assets.py`.

## The pictures in the README

`pcm30/images/` holds pictures of the interface for the public README, so they must show no logos. Make
them with a clone of `livi/` that has no `ui/assets/local/`:
`openp2000_simulator --width 400 --height 240 --output DIR --check`. In use, from the test's names:
`home`, `phones-list` (phones), `compact-tile-1` (carplay), `artwork-media` (media), `settings`,
`dsp-eq-sent` (equalizer), `reverse-no-sensors-left` (reverse), `touch-cross-1` (touch-calibration),
`setup-welcome` (first-start).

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
