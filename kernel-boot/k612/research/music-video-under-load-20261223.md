# Music and video on a busy core after 0.7.2

Work of 2026-12-23. **On the car 2026-12-23:** the owner ran 0.7.2-alpha.calltest2 and
reports that it works perfectly. No dump was taken, so the causes below and every number are still offline or
inferred, and it is not known how often the catch-up ran. Released as 0.7.3.
Labels as in [call-audio-choppy-20261222.md](call-audio-choppy-20261222.md): **[car]**, **[off]**, **[R]** read in
the source, **[I]** inferred.

## The report

Driving with 0.7.2's settings **[car, owner's report]**: calls are smooth; music is a tiny bit choppy every once
in a while, and when the screen moves a lot; during a call the video is choppy with a backlog of frames.
No log of that drive exists.

## Findings

1. **A priority leaked.** GStreamer runs streaming tasks on a pool of threads. 0.7.2 raises the threads of Siri,
   call and prompt outputs to FIFO 5 at their start, and nothing lowered them at their end **[R]**, so the
   next task on that thread ran in real time too **[off, reproduced]**. In the calltest1 dump (run35) the
   thread `rtpjitterbuffer` at FIFO 5 with 9.8 % while only music plays is then most likely the music's own
   decoder **[I]**, not a parked output as the earlier note supposed.
2. **Music depended on a normal-priority thread every 21 ms.** `pipewiresink` hands each graph cycle its audio
   from its client loop (`pipewire-main-l`). A missed cycle is silence, however much is queued **[off]**.
   The decoder also worked only when a packet was due.
3. **Parked outputs kept playing silence.** Three of them: 16/21/15 CPU ticks (PipeWire/pulse/host) in
   25 s playing, 13/0/0 paused **[off]**.
4. **The video catch-up asked once per stream** **[R]**. In run35 the ask went at 40.6 s and skipped 40 pictures;
   the next two windows ran at a decoder p50 of 512 ms with no ask left **[car]**.
5. **Periodic work:** `p2000-state flash-sync` takes about 95 ms of CPU every 5 s (218 ticks in about 23 passes,
   run35) **[car, estimate]**.

## Changes

| What | Where | Back to 0.7.2 (`carplay.env`) |
| --- | --- | --- |
| A raised thread gets its old priority back | patch 0118 | none |
| Parked outputs pause 1 s after their last use | 0119, `LIVI_AUDIO_WARM_PARK=paused` | `=playing` |
| PipeWire client loop at FIFO 12 | 0120, `LIVI_AUDIO_PW_LOOP_PRIO=12` | empty value |
| Music decoded up to 400 ms ahead, at normal priority | 0120, `LIVI_AUDIO_MEDIA_AHEAD_MS=400` | `=0` |
| The two threads after that queue at FIFO 4 | 0120, `LIVI_AUDIO_MEDIA_THREAD_PRIO=4` | empty value |
| Catch-up all session: asks at least 10 s apart, up to 60 s when one skips nothing | 0122 | `LIVI_VIDEO_CATCHUP_REARM=0` |
| No zeroing of 64 KiB per socket read | 0123 | none |
| `flash-sync` at nice 19 | `install/p2000-state` | none |

The order is PipeWire 88/83, canceller 60, music hand-over 12, call network thread 10, calls 5, music pacing 4,
then everything else (decoding music, video, the UI).

**Kept:** the call settings of 0.7.2; the 1024-frame cycle; 60 fps (the owner's choice, again on 2026-12-23).
**Off:** `LIVI_VIDEO_PACE` (0125) stops reading the video socket while the decoder is behind, so that the phone
sends fewer pictures. How an iPhone answers that is unknown.

## Measured offline

Music (P2000 root under qemu, null DAC, 14 s of tone, normal-priority work stalled every 1.5 s): stalls of 50, 200
and 300 ms made 271, 1636 and 2532 ms of gaps before, none after; 380 ms none after (not run before).
At 44.1 kHz there is one 21 ms gap at the start, before and after, and one of five stalled runs had
a 64 ms gap, unexplained. Stalls at FIFO 5 and above still make gaps.

Video (a model of a 30 s call, 55 pictures/s in, 35 decoded): the mean delay falls from 5.4 to 1.7 s, the worst from
10.9 to 3.8 s. A long overload is then a series of delays and jumps, not evenly fewer pictures.

## Checks

Fork, patches 0118 to 0125 together, in `mrlivi-builder:0.1`: livi-audio 81, livi-output 180, livi-screen-stream 16,
livi-video 61, livi-video-player 61 tests pass. Clippy and fmt complain only about files not changed here
(`picture_mark.rs`, `arkfb_smoke.rs`, `audio_gate.rs`). `git am` of the series gives the tested tree. The offline shell suites
pass. Not run: track skip and pause, music under a live call, a video skip through a real decoder.

## Car test

1. Music for several minutes, then move the map a lot. Listen for gaps.
2. Skip and pause tracks: no old audio, no delay.
3. Siri and a navigation prompt, over music and after a silence: a clean start, no click, no cut end.
4. A call of a few minutes while moving the screen: the call as smooth as in 0.7.2, the picture current.
   A dump **during** the call, a second one after it.
5. In the dump: `catch-up:` lines; `lag_max=` in `[cp_screen] recv`; in `audio.txt` `pipewire-main-l` at FIFO 12 and
   no music or video thread at FIFO 5. `PipeWire client loop not found` means change 0120 did not take.
