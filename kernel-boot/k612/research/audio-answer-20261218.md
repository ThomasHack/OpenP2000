# The media audio stream's slow answer (2026-12-18)

When a phone starts wireless CarPlay, core asks the media host (`livi-gst-host`, crate
`livi-output`) for the media audio stream's ports and waits 4 s (`ANSWER_TIMEOUT` in
`livi-media/src/output.rs`). The phone's SETUP waits with it.

| build | audio asked (uptime) | answer | pipewire-pulse ready |
|---|---|---|---|
| speedtest1 | 27.32 | 0.35 s | 21.59 |
| speedtest2 | 22.26 | none within 4 s, port 0 | 20.16 |
| speedtest3 | 24.08 | 5357 ms (29.42) | 22.02 |
| speedtest3, second media stream | 35.62 | 43 ms | |

## The path, from the code

Core sends `OP_AUDIO_OPEN`. The host reads it on its glib main loop (`process.rs`, one fd
watch), and `Host::open_audio` (`audio.rs`) does, in order and on that loop:

1. `create_speaker` (`gst.rs`): `livi_audio::player::Player::new` (pipeline description,
   `gst::parse::launch`, with an output device set also the sink to READY and back), then
   `start()` (`set_state(Playing)`; for `pulsesink`, NULL to READY connects to the audio server
   and waits for it), then the one-time Opus/microphone prewarm thread is spawned.
2. `listen_audio`: binds the data and control UDP sockets, starts their reader threads.
3. Replies `REPLY_AUDIO_PORTS`.

The same loop reads the phone's video connection (`livi-screen-stream`, fd watch) and pushes
the frames to the video pipeline, and runs the 5 s `[cp_screen] recv` stats timer.

## What the speedtest3 logs prove

- The plugins were loaded before the request: `prepared 16 elements in 3317 ms` at 21.16
  (uptime), the audio request at 24.08.
- The host's main loop was blocked during the wait. The stats timer prints a `[cp_screen] recv`
  line on every 5 s tick that saw frames. Frames reached the decoder before 24.14 (`decoded
  format` line) and the first picture was shown at 25.54, but no stats line appears until after
  the Opus prewarm's first line, which `create_speaker` starts only after the AAC output's
  `start()` returned. The tick due at about 28 s did not run. speedtest2's first stats line
  after the stall counted 9 frames in 5 s.
- The blocked part is inside `create_speaker` or before the command was taken up; the reply
  follows the prewarm thread's start within the same call, and `listen_audio` only binds two
  sockets.
- A later media stream in the same run (43 ms) builds the same pipeline with a new sink:
  the slow case is the first output of the run, about 2 s after pipewire-pulse came up, while
  the video pipeline started and wireplumber was still busy (2.0 s CPU and 39 major faults by
  46 s).

## Not proven (inference)

Which step inside `create_speaker` took the seconds. The likeliest is the sink's first
connection to pipewire-pulse (blocking NULL to READY) while the audio server and wireplumber are
still settling, on one CPU shared with the video start. A slow `parse_launch` is less likely
(the plugins were loaded), and the main loop waiting on video data is unlikely (the video
pipeline's pushes do not block). The logs have no line inside the call, so this stays open.

## Change (LIVI fork, branch `openp2000/audio-answer`)

- `c0e7d751` OpenP2000: the media host logs each audio stream's answer. Line:
  `[output] audio stream 0x.. (AacLc) answered: ports a/b in N ms, output M ms (uptime U)`.
- `7b5f623b` OpenP2000: audio outputs start off the media host's command loop. New module
  `livi-output/src/late.rs`. The output is built and started on a thread; the loop waits up to
  250 ms (`LIVI_AUDIO_START_WAIT_MS`), so a quick output behaves as before. A slower one is
  answered without it once the sockets are bound; packets that arrive meanwhile are held (the
  newest 64, about 1.5 s of AAC) and played first, and volume, EQ and visualizer settings are
  applied when it is ready. New lines: `output built in N ms, started in M ms`, `output not
  ready after 250 ms, answered without it`, `output ready N ms after the ports were answered:
  H held packets played, D dropped`.

Expected on the car (not confirmed): the media audio SETUP answered within about 0.3 s, and the
video no longer frozen while the first audio output starts. The output itself may still take
seconds to start, so the first seconds of music may be dropped or played late; the new lines
will say how long and in which step.

## Checks

Offline, in `mrlivi-builder:0.1`: `cargo test -p livi-output` 114 passed, 0 failed (105 before,
9 new in `late`); 6 of the 9 fail when the build is made to wait for the output (the old
behaviour); `cargo test -p livi-media` 34 passed; the `late` tests 30 of 30 repeats passed;
`cargo fmt --check` and `cargo clippy --all-targets` on `livi-output` clean. Not run: the armv7
app build, anything on the car, a test with real GStreamer and pipewire-pulse.

## Risks

- An output that fails after the answer leaves the stream silent (logged); before, the stream
  got port 0, also silent.
- Held packets are timestamped when played, so a late output plays up to about 1.5 s behind
  for media streams; low-latency streams have the delay servo.
- The audio start now runs concurrently with the main loop (video); on one CPU it still
  competes for time.
