# Known limits of the window buffer

These limits come from the RTL and are not fixed on this branch. The generator, `window_poc/gen_window_buffer.py`, keeps the numeric ones as named constants and rejects configurations outside them.

## Configuration

| Limit | Cause |
|---|---|
| 8-bit pixels only | `BPP = 8` in the generator, `DataType` in `datatypes.bsv` |
| K <= 5 | The overlap word is 32 bits (`WORDSIZE`), which holds K-1 <= 4 rows. The window word is 256 bits (`OutBits`), which holds K*K <= 32 pixels. |
| W <= 1023 | `image_width` and the column counters in `mkLine` are 10 bits |
| P <= 32 | `WindowBuffer.bsv` has 32 pending-window registers (`rg_pend`) |
| P < K only when P = K-1 | `WindowBuffer.bsv` configures `mkLine` with `loop_over=1, s1=1, s2=P, s3=P, s4=K-1`. That is correct only when one store-only fill sweep holds all K-1 overlap rows. |
| `MEMIN = (P+K-1)*8` >= 32 | `mkLine` does not elaborate when `MEMIN` is narrower than `WORDSIZE` |

The P < K settings were validated on `main` in the standalone testbench for K=3, P=2 and K=5, P=4.

W, K and P are fixed when the hardware is built. `win.cfg` does not take them as operands.

## Memory

The overlap memory in `mkLine` is requested with 4096 entries for every configuration, although one row needs only W entries. The generated BRAM can be larger than requested.

## Use

- `win.cfg` is needed before every image. `win.start` does not reset the row and column state.
- In scalar mode, software must read the windows of one image before the next `win.cfg` or `win.start`. Both wait for the running stream to finish, and the stream cannot finish while its windows have nowhere to go. With too many unread windows the core hangs. With W=16, K=3, P=8, `win.cfg` hung after 0 and after 100 of 196 windows were read, and completed after all 196.
- `win.get` waits forever if no window is coming.
- Image height is not a parameter. It follows from the beat count given to `win.start`, so software must pass whole strips. If the height is not a multiple of P, the last strip must be padded, and the window buffer also returns the windows that contain padding rows.
- Unused bytes of a beat must be zero. For P < 8 they overlap the padding lanes of the strip.
- The D-cache handles one request at a time, so the window buffer never has more than one beat in flight.
- A D-cache exception during a stream does not trap. The simulator prints an error and the beat is replaced with zeros.
- `win.start` with a count of 0 completes without producing windows.

## Vector drain mode

- The consumer, `window_poc/WinVecConsumer.bsv`, is a simulation model. It writes files with `$fwrite` and returns nothing to the program. A real design needs its own consumer in its place.
- `win.get` never returns in this mode, because no window is sent to it.
- `win.cfg` can discard the last windows of an image. The stream counts as finished once its last beat is in `rg_pend`, even if the consumer has not taken that beat, and `win.cfg` clears `rg_pend`. With W=16, K=3, P=8 and `+vec_stall_slow`, a `win.cfg` right after `win.start` left 188 of 196 windows in the dump. `main` does the same. With a consumer that never stalls, all 196 arrived. To be safe, first wait until `win.stat` selector 10 shows the full window count and bit 0 is 0; with that wait, all 196 arrived in the stalled run too.

## Unused logic

- `mkMerge` stores the `configure` arguments `a` and `m` in `kernel` and `mx`, and ignores `bx`. None of them affect the output.
- `mkLine` has `get_ready`, `has_input` and `get_count` methods that the wrapper does not use.
- `params.bsvh` defines macros that no source uses, such as `TOUT`, `ROUT`, `VLEN`, `L0` and `MAX_WINDOW`.

They were kept so that the generated sources match the validated ones on `main`.

## SoC coverage of the throughput fix

The throughput fix had not been run inside the SoC before this branch. It has now been run there for these (W, K, P):

- Compared with `main` plus the fix: (16, 3, 4), (16, 3, 8), (16, 3, 16), (16, 5, 8), (32, 5, 16)
- Release only: (16, 3, 2), (16, 5, 4), (15, 3, 3), (15, 3, 5), (16, 4, 4), (16, 2, 4), (16, 4, 8), (64, 3, 32)

Those runs used scalar mode. Vector mode was run only for (16, 3, 4), (16, 3, 8) and (16, 3, 16), each compared with `main` plus the fix.

The largest image run in the SoC is 64x64. Larger images were run only in the standalone testbench on `main`. The ISA regression was run only with W=16, K=3, P=8 in scalar mode.
