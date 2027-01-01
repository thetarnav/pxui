# PxUI frame-time benchmarks

`make bench` builds one headless runner with `-define:PXUI_ENABLE_TRACE=true` and runs both scenarios. It uses `core:flags` in Unix style: `--name value` or `--name=value`. See `./build/bench --help` for options and accepted values:

```sh
make bench BENCH_ARGS='frame --groups 50 --churn stable --transition-stride 32'
./build/bench siblings --siblings 1200 --pattern reversed --frames 120 --warmup 20 --trials 5
./build/bench frame siblings --frames 10 --warmup 2 --trials 1
```

| Scenario | Default workload |
|---|---|
| `frame` | Groups of 32 fixed-size leaves at three tree sizes; stable IDs or 25% of leaf IDs replaced each frame. One draw request per leaf. `--transition-stride N` declares a width transition every N leaves (0 disables them); it stresses metadata, not running animations. |
| `siblings` | 1,200 root siblings: ordered, reversed every other frame, all IDs replaced every third frame, or one child alternately removed and reinserted at the tail or middle. No draw requests. |

Bare positional names select scenarios; no names selects both. Defaults are 120 measured frames, 20 warm-up frames and 5 trials. The shared runner installs PxUI's built-in trace sink only during measured frames. It adds `Frame` and `Build` scopes around the scenario, and the engine supplies `Frame Begin`, `Frame End`, its nested scopes, and `get_draw_commands` when applicable. `trace.fini()` emits one inclusive summary per case across all trials. `runs` is the number of times a scope ran; `stddev` is the standard deviation of those samples. Parent timings include their descendants and instrumentation overhead, so don't add nested scope totals together. Initialization, shutdown, warm-up, rendering, and temporary allocator resets are excluded. Both scenarios check component state; the grouped scenario also checks the command count.

## Compare revisions

Use the same benchmark sources, trace sink, trace flags, Odin version, and machine. Build with `odin build benchmarks -o:speed -define:PXUI_ENABLE_TRACE=true -out:build/bench` in each checkout. Run both binaries with identical arguments in alternating order; on Linux, optionally pin each invocation to the same available CPU with `taskset -c CPU`. If you copy the fixtures into an earlier checkout, use a compatible version of the same trace sink and compare scopes with the same meaning.

These are CPU timings of a trace-instrumented build. Don't compare them directly with the old stopwatch medians in [`docs/performance.md`](../docs/performance.md), or interpret them as renderer or cache-miss measurements.
