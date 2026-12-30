# PxUI frame-time benchmarks

Run `make bench` from the repository root. Both fixtures are headless, single-threaded, and exercise the public PxUI API. They require Odin and the repository's pinned submodules, not a graphics backend.

| Fixture | Workload | Reported time |
|---|---|---|
| `frame` | Groups of 32 fixed-size leaves at three tree sizes; stable identities or 25% of leaf IDs replaced each frame. One draw request per leaf. | `frame_begin`, build, `frame_end`, CPU draw-command generation, and total. |
| `siblings` | 1,200 root siblings by default: ordered, reversed every other frame, or all IDs replaced every third frame. No draw requests. | Build and total CPU frame time. |

Each cell is the median of five trial means, in microseconds per frame. Each trial discards warm-up frames and then measures 120 frames. Initialization, shutdown, display/rendering, and temporary allocator resets are excluded. Both fixtures check retained and fresh component state; the grouped fixture also checks the command count. `frame` accepts `-define:PXUI_BENCH_ANIMATION_STRIDE=32` to declare one fixed-width transition per group (`0` means none and `1` means every leaf); this stresses metadata, not running animations. `siblings` accepts `-define:PXUI_BENCH_SIBLINGS=N`.

## Compare revisions

Use the **same benchmark sources** against each engine revision. To compare against a revision that predates or changes the fixtures, create a disposable checkout, initialize its pinned submodules and copy these two source directories into its `benchmarks/` directory. From each checkout:

```sh
mkdir -p build
odin build benchmarks/frame -o:speed -out:build/bench-frame
odin build benchmarks/siblings -o:speed -out:build/bench-siblings
```

Use the same Odin version, flags, and machine. Run the before and after binaries in alternating order; on Linux, optionally pin each invocation to the same available CPU with `taskset -c CPU`. Report separately by workload and phase. CPU timings here are not a renderer or real-host benchmark and do not measure cache misses.

Historical results and decisions: [`docs/performance.md`](../docs/performance.md).
