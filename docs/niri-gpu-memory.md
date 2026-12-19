# Finding the GPU memory leak on phoenix

On 2026-12-07, 2026-12-09 and 2026-12-15 phoenix's desktop session ran out of
memory and swap. At the last one, the kernel reported 62 GiB of GPU buffers
(`ttm_pool_alloc_page`) and 27 GiB of shared memory, while all processes
together had under 8 GiB resident. Process RSS therefore cannot show the leak.

`niri-trial-metrics` samples every five minutes into `~/.local/state/niri-trial/`:

| File | Contents |
| --- | --- |
| `metrics.csv` | niri and Noctalia RSS, niri CPU ticks, VRAM in use |
| `gpu-totals.csv` | Whole system: VRAM, GTT (GPU buffers in RAM), shared memory, swap |
| `gpu-processes.csv` | Per process: VRAM, GTT, `cpu` (buffers moved out of GPU reach), and how much of it is shared |

To read them, run `gpu-memory-report [hours]` on phoenix as the desktop user
(default: the last 24 hours). It prints the system totals over time, then the
processes whose GPU memory grew most. Samples exist only while a desktop
session has GPU clients, so let one run for a few hours first.

How to read the result:

- A buffer shared between a client and niri counts for both, so rows do not
  add up to the totals. Growth in niri alone points at niri; growth in a
  client and niri together points at that client, or at niri not releasing
  its buffers.
- An old `last-seen` means the process exited; its `now` is its last sample.
- If `gpu-totals.csv` grows and no process does, the holder is either a
  process whose `fdinfo` this user cannot read or the kernel driver.
- The leak was about 7 GB an hour on 2026-12-08. Growth of a few hundred MiB
  that levels off is ordinary caching.

A similar leak on niri 26.04 with another shell, while locked with monitors
off: <https://github.com/duxlabs-dev/dux-shell/issues/4705>. Note whether the
session was locked or the monitors were off when growth started.
