# Tape Swap: automatic cassette playlists

For Tekkit SMP / CC:Tweaked and Computronics. Connect a Crystal Chest and a Tape Drive with active wired modems. The program only moves and plays cassettes; it never rewrites audio or changes cassette labels.

## Install or update

Download `tape_swap.lua` to the Minecraft computer. Existing `tape_swap.cfg` and `tape_swap_lights.cfg` remain unchanged. If this is a fresh setup, run `peripherals`, then `tape_swap config CHEST_NAME DRIVE_NAME` with the exact names shown. Leave a free slot if a cassette is already in the drive.

## Playback

| Command | Result |
| --- | --- |
| `tape_swap playlist` | Play all cassettes in ascending chest-slot order, then repeat. |
| `tape_swap shuffle` | Play each cassette once per shuffled round, then reshuffle. |
| `tape_swap playlist 96 once` | Play one round, then stop. |
| `tape_swap shuffle 48` | Shuffle with a 48 kHz fallback for unmarked cassettes. |
| `tape_swap 6 96` | Play the cassette in chest slot 6. |
| `tape_swap list` | List cassettes and the inserted tape. |
| `tape_swap eject` | Return the inserted tape to a free chest slot. |

While a playlist runs, press **N** to skip or **Q** (or Ctrl+T while waiting) to stop. The current cassette is returned to its original slot. Keep the computer open and do not manually change the drive or chest during the queue. An occupied return slot or uncertain item transfer stops the queue for inspection.

## Mixed sample rates and exact song lengths

Unmarked cassettes default to 96 kHz (speed 2). For older 48 kHz recordings, use a 48 kHz fallback or store the exact timing of the cassette with a unique label. Label suffixes such as `[48k]` or `[96k]`, and `[3:45]` for duration, are recognized when present. A saved timing overrides the label suffixes and the command fallback.

Example, using the exact label printed by the drive:

```text
tape_swap timing "My song" 3:45 48
```

This records the sample rate and duration in `tape_swap_timing.cfg`. It does not modify the cassette. Use unique labels; two cassettes with the same label share the same setting. Durations use minutes:seconds, up to 128 minutes. Without a recorded duration or duration suffix, Computronics does not know where the song ends on a raw DFPWM tape. Playback continues until the physical tape ends, including any unused space. Press N to skip.

## Disco lights

The existing light settings work for playlists as well. For example `tape_swap lights left 150` configures the bundled cable and BPM. The light watcher follows playback automatically and stops when the queue exits. `tape_swap lights off` removes the light configuration.

The playlist and inventory transfer logic was tested with simulated peripherals; on-server testing is still needed. No Windows bridge or video-wall update is required.
