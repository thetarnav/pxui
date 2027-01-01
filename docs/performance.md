# PxUI performance: element storage and allocation

This ledger summarizes the element-storage exploration, starting from `3f64175`. Temporary spikes were removed; reusable frame-time fixtures and run instructions are in [`benchmarks/`](../benchmarks/README.md).

## Decisions

| Change | Status | Why |
|---|---|---|
| Rotate two draw-request buffers | Applied | Removes a copy at frame begin without changing draw-request handles, memo replay, or element storage. Retains both buffers' peak capacities until shutdown. |
| Reuse root memo entries | Applied | The root is never pushed, so its memo entries need their per-frame match flag reset in `frame_begin`. The regression verifies that a stable root memo builds only once and keeps drawing on subsequent frames. |
| Reuse persistent user-state slots | Removed experiment | Historical synthetic churn results are retained below; the pool integration and its compiler mode were removed. Heap allocation through the allocator passed to `init` remains. |
| Compare fixed-budget TLSF for state | Removed experiment | Historical mixed-state results are retained below; the allocator integration and compiler modes were removed. |
| Replace element storage with grouped SoA | Research | Handle-oriented API boundaries make this viable, not a requirement to keep ordinary `^Element`. A caller using a resolved pointer would use an Odin SoA row pointer after migration; benchmark actual tree walks and frame scans before changing the store. |
| Skip the matched previous-sibling prefix | Applied | Ordered stable trees no longer restart matching at the head for every child. The cursor lives in a slot-indexed side table; the suffix scan preserves first-unmatched lookup on duplicates and reorder. |
| Move optional animation inputs out of frame records | Applied | Frame rollover copies and clears 464 bytes per record instead of 736. Sparse buffers preserve previous-frame animation inputs for memo and exit replay. |

## Draw-request buffers: engine A/B

Linux amd64, i5-8265U, Odin `dev-2026-12:0cb00f889`, `-o:speed`, CPU 3. Five trials, 20 warm-up frames and 120 timed frames per trial; table shows the median of trial means. The tree has 32 leaves per group, with 32 bytes of user state and one draw request per leaf. Churn replaces 25% of leaf identities every frame. Total includes frame begin/build/end and CPU command generation, not rendering or the caller's temp reset.

| Live elements | Churn | Frame begin: clone → rotate (µs) | Frame total: clone → rotate (µs) |
|---:|:---:|---:|---:|
| 133 | no | 6.7 → 5.4 | 42.7 → 42.9 |
| 133 | yes | 6.9 → 5.6 | 51.6 → 50.8 |
| 1,651 | no | 114.5 → 89.0 | 657.5 → 631.2 |
| 1,651 | yes | 124.1 → 98.1 | 826.8 → 815.1 |
| 7,921 | no | 1,214.0 → 1,001.8 | 6,880.5 → 6,720.1 |
| 7,921 | yes | 1,305.2 → 1,063.2 | 8,502.2 → 8,205.9 |

The 7,921-element case avoids copying 2,334,720 bytes of draw requests per frame. A reverse-order run confirmed the frame-begin improvements for the medium/large trees. The total-frame improvements are smaller and more sensitive to noise. The external memo replay regression also checks emitted colors/rects over alternating memo hits/misses and checks that rotating previous requests does not allocate from the caller's temp allocator.

## Retained user state: allocator spike

For 120,000 initial 136-byte states, retaining 30,000 and replacing the rest four times, median local timings were 19.30 ms for the heap, 6.26 ms for a preallocated one-size-class pool, and 29.51 ms for an append-only arena. Survivor addresses, alignment and zeroing checks passed. The arena consumed about 62 MiB of payload backing because it kept replaced generations. Real `element_push` state survives across frames and into delayed element destruction, so a frame-reset arena is not a suitable default for this data. The work uncovered a mismatch between the explicit allocation owner and the ambient allocator used at destruction; the branch now frees user state through the allocator passed to `init`, after cleanup callbacks.

### Removed page-pool integration (historical results)

These are historical measurements from the removed pool integration. The 16 KiB pages per size class (16–2,048 byte slots) reused retired slots; large and over-aligned states used the backing allocator. Pages retained their high-water capacity until shutdown. The allocator modes and their `make` target are no longer available.

Incremental whole-frame results, with draw rotation and root memo reuse held constant (µs, median across three alternated invocations of each binary):

| Live elements | Churn | Heap | Pool |
|---:|:---:|---:|---:|
| 133 | no | 41.9 | 42.0 |
| 133 | yes | 49.8 | 47.1 |
| 1,651 | no | 590.0 | 579.6 |
| 1,651 | yes | 784.4 | 709.9 |
| 7,921 | no | 6,457.5 | 6,310.0 |
| 7,921 | yes | 7,779.3 | 7,370.7 |

This is roughly a 5–10% median win on the churn cases, not a 3× engine speedup. Whole-run noise was substantial (one large pool result rose to 11,003.4 µs). In a separate baseline-vs-combined run, the 7,921-element churn median went from 9,532.2 to 8,768.9 µs, while stable-tree medians at that size were effectively unchanged (7,730.8 vs. 7,754.3 µs). Don't generalize the compound speedup without testing a real app's payload mix and high-water usage.

## Removed TLSF integration: historical measurements

The following mixed-state benchmark ran 5,941 elements with five payload sizes and types. Same draw rotation, memo handling and sibling matching in every mode; no drawing. Times are medians of three alternated invocations, in µs/frame. Ranges in parentheses show run-to-run variation. Its spike source and run instructions have been removed.

| Allocator | Stable total | Churn build | Churn frame end | Churn total |
|---|---:|---:|---:|---:|
| Heap | 4,433.7 (3,856.2–5,652.6) | 1,770.9 | 3,200.6 | 5,763.7 (5,547.4–7,820.4) |
| Size-class pool | 4,036.3 (3,694.4–4,292.2) | 1,767.4 | 3,372.5 | 6,028.4 (5,766.5–6,157.1) |
| TLSF, 1 MiB + fallback | 4,007.4 (3,834.0–4,308.1) | 1,700.9 | 2,886.7 | 5,327.2 (5,086.8–5,422.7) |

| Allocator | Full tree | Peak under churn | After shrinking | After all elements removed |
|---|---:|---:|---:|---:|
| Heap | 832,320 B | 1,040,400 B | 99,984 B | 0 B |
| Size-class pool | 1,219,072 B | 1,224,832 B | 1,198,720 B | 1,196,032 B |
| TLSF, 1 MiB + fallback | 1,060,232 B | 1,139,984 B | 1,048,640 B | 1,048,640 B |

All modes returned tracked outstanding bytes to zero on shutdown. These numbers track caller allocations, not RSS. TLSF was about 8% faster than the heap and 12% faster than the size-class pool on this churn fixture; stable pooled modes were too close to distinguish. A single 512 KiB TLSF trial retained 524,352 B after removal, but isn't enough to select a capacity. The heap remains the default: this fixture doesn't establish that TLSF is worth the retained memory in a real app.

The experiment deliberately leaves TLSF growth disabled. In the installed Odin version, growth rejects requests larger than its configured chunk after alignment overhead. Its growth failure path also installs a new block before allocating the tracking record; if that metadata allocation fails, `destroy` cannot reclaim the untracked block. Recheck that path before enabling growth. Ordinary fixed-budget exhaustion, including from alignment gaps, goes to the caller's allocator instead.

## Element layout and likely bottlenecks

- The baseline `Element` is 1,656 bytes and its static map is 16,600,016 bytes on this build. The frame records are 736 bytes each; copying current to previous and clearing current writes 1,472 bytes of logical field storage per active element. The two sets of transition and exit-request arrays account for 560 bytes per element; active animation records already live in a separate 52,016-byte static map. Memo replay and exit behavior still need prior input, even though many other readers only use previous links/geometry.
- Odin `using` groups support promoted selectors without splitting each member into a field column. The synthetic 248-byte model row (48-byte hot group plus 200-byte cold group) read the same fields in each layout and verified equal checksums. The 8,000-row runs showed no consistent grouped advantage; larger scans exposed the ordered/scattered trade-off. One stride-checked run (ns/row):

  | Rows | Walk | AoS | Nested groups | Per-field SoA |
  |---:|:---|---:|---:|---:|
  | 8,000 | ordered | 4.63 | 4.85 | 3.33 |
  | 8,000 | scattered | 6.07 | 5.34 | 6.27 |
  | 1,000,000 | ordered | 14.51 | 13.34 | 7.17 |
  | 1,000,000 | scattered | 24.89 | 29.69 | 48.81 |

- A compiler probe verified `#soa^Elements_Array` parameters, `using` conversion to the handle, nil/Maybe, and rejection of stale generations. A fixed-column handle store can preserve slot indices and use the explicit row pointer for resolved views. Compaction or backing-array relocation would require remapping and tighter pointer-lifetime rules. Keep handles at identity boundaries rather than treating a raw AoS pointer type as a requirement.
- A handle map slot scan and a dependent tree walk have different locality. The sibling cursor improves one traversal without changing field layout.

## Matched-sibling cursor

A frame-local, slot-indexed cursor skips already matched prefixes, with a suffix scan for out-of-order IDs. A cursor inline in `Element` increased its stride and the measured reversal cost by roughly 25%; the side table keeps the old stride at a cost of 80,000 bytes per context. Duplicate IDs still reuse the first unmatched prior child. The tests cover reordered duplicates and duplicate state used by memo replay.

The [wide-sibling benchmark](../benchmarks/README.md) measured the following with heap state allocation and request rotation held fixed. These are whole CPU frame times (ms, range of two invocations' medians); no renderer or commands are involved.

| Pattern | Head scan | Cursor + suffix scan |
|---|---:|---:|
| Ordered | 7.88–8.13 | 0.29–0.31 |
| Reverse every other frame | 7.78–8.16 | 8.36–8.38 |
| Replace all IDs every third frame | 16.09–16.42 | 13.88–14.17 |

Reversal remains quadratic and was modestly slower here. In the 32-leaf groups fixture, with rotation and heap allocation held fixed, the cursor reduced the 7,921-element stable build phase from about 1.93 ms to 1.15 ms. The more extreme wide result is a workload bound, not a typical application speedup.

## Sparse animation inputs: reduce frame copy and clear

Transitions and exit requests were 280 bytes inline in each `Element_Frame_Data`, even for non-animating elements. Each frame record now has a zero-default, 1-based index into a packed list of animation inputs. The lists rotate alongside draw requests; appending a new record initializes it, and memo/exit replay copies an input record into the current list and updates its index. The active animation handle map is unchanged. The two lists reuse their backing buffers and retain their high-water capacity until shutdown. Callers use the same `transition*` and `animate_exit` procedures; raw access to the former inline fields is no longer available.

On Linux amd64 the inline rollover fell from 736 to 464 bytes per record (544 fewer bytes of combined copy and clear per live element); `Element` fell from 1,656 to 1,112 bytes. That is 5,440,000 fewer bytes in the fixed element map, before accounting for sparse-list backing. In the 7,921-element fixture, the rollover writes 4,309,024 fewer logical bytes per frame, excluding optional records written during build/replay. These are structure sizes, not cache-counter measurements.

| Leaves declaring transitions | Churn | Frame begin before → after (ms) | CPU frame before → after (ms) |
|---|:---:|---:|---:|
| None | no | 1.029 → 0.632 | 5.951 → 4.347 |
| None | yes | 1.098 → 0.703 | 7.971 → 6.344 |
| 1 in 32 | no | 1.009 → 0.638 | 6.035 → 4.366 |
| 1 in 32 | yes | 1.108 → 0.707 | 7.971 → 6.400 |
| Every leaf | no | 1.019 → 0.638 | 5.982 → 4.979 |
| Every leaf | yes | 1.100 → 0.709 | 7.976 → 7.085 |

Same grouped fixture and host as the draw-buffer comparison, pinned to CPU 3. Figures are medians across three alternating invocations (each invocation reports medians of five 120-frame means). Draw rotation, sibling matching and heap allocation are held constant. The transition sweep declares width transitions on fixed-size leaves; it stresses storage and lookups, not running animations. External tests cover interpolation after memo replay, clearing a transition on a regular rebuild, and an exit animation continuing through multiple rollovers before destruction.

See the [benchmark instructions](../benchmarks/README.md) for the stride switch used in the comparison.

## Final cumulative comparison on `dev`

Compared pre-exploration `3f64175` with the merged runtime and benchmark commit `8a4eac2`. Both binaries used byte-identical fixture sources and the same pinned submodules. Linux amd64, i5-8265U, Odin `dev-2026-12:0cb00f889`, `-o:speed`, CPU 3. Each table cell is the median across three alternating invocations; each invocation reports five trial means summarized by their median. No transitions are declared in the grouped fixture. All figures are CPU time in µs/frame; the runtime changes are measured together, not attributed to one optimization.

| Live elements | Churn | Frame begin before → after | Build before → after | Frame end before → after | Draw before → after | Total before → after | Less total time |
|---:|:---:|---:|---:|---:|---:|---:|---:|
| 133 | no | 6.6 → 3.8 | 16.9 → 7.8 | 11.4 → 11.1 | 8.7 → 8.9 | 43.4 → 32.2 | 26% |
| 133 | yes | 7.0 → 4.3 | 22.7 → 21.0 | 13.3 → 12.5 | 8.9 → 9.0 | 51.6 → 46.5 | 10% |
| 1,651 | no | 106.5 → 58.9 | 226.0 → 114.0 | 179.0 → 170.8 | 120.7 → 127.5 | 630.1 → 471.2 | 25% |
| 1,651 | yes | 118.3 → 63.4 | 322.8 → 298.9 | 229.7 → 208.7 | 129.4 → 139.4 | 800.1 → 715.8 | 11% |
| 7,921 | no | 1,180.1 → 714.2 | 1,954.9 → 1,044.9 | 2,328.7 → 1,987.0 | 1,278.4 → 1,070.3 | 6,743.9 → 4,816.4 | 29% |
| 7,921 | yes | 1,268.9 → 740.7 | 2,682.6 → 2,220.8 | 2,907.2 → 2,440.6 | 1,476.5 → 1,249.0 | 8,297.4 → 6,639.8 | 20% |

| 1,200-sibling pattern | Build before → after | Total before → after | Less total time |
|---|---:|---:|---:|
| Ordered | 8,020.3 → 43.5 | 8,308.2 → 260.9 | 97% |
| Reverse every other frame | 7,958.8 → 6,603.2 | 8,234.6 → 6,860.0 | 17% |
| Replace all IDs every third frame | 16,470.6 → 11,364.4 | 16,884.2 → 11,682.0 | 31% |

The reversal result is cumulative: the cursor-only experiment was modestly slower for that pattern and remains quadratic. These fixtures exclude rendering and real application logic. Baseline `make test check` passed 54 tests; merged `dev` passed 61, and `make bench` ran both fixtures.

## Historical incremental comparison

First invocation of each binary from one alternated run, whole-frame µs; the reverse-order second pass had the same direction from baseline to all changes. The tiny differences between the two final builds on stable trees are not a pool adoption signal; the pool column is a removed experiment.

| Live elements | Churn | Original | Rotate + memo/owner fixes | Also sibling cursor | Also opt-in pool |
|---:|:---:|---:|---:|---:|---:|
| 1,651 | no | 649.5 | 662.9 | 508.2 | 500.6 |
| 1,651 | yes | 902.5 | 795.3 | 753.2 | 757.6 |
| 7,921 | no | 6,275.3 | 6,632.6 | 5,824.8 | 5,772.0 |
| 7,921 | yes | 8,078.0 | 8,120.2 | 7,833.0 | 7,587.1 |

## Adaptive sibling index (archived experiment)

The indexed matchers are preserved on `experiment/indexed-sibling-matching`; the main engine uses the exact-key linear scan. The measurements below are historical comparisons, not current defaults.

Compared `f737bbc` with hash-plus-exact matching, exact scanning, a sorted fallback, and a hash-index fallback at three probe budgets. All variants used identical fixtures, `-o:speed -define:PXUI_ENABLE_TRACE=true`, Odin `dev-2026-12:0cb00f889`, Linux amd64, and CPU 3 on an i5-8265U. Each cell below is the median of six interleaved invocation means in µs (whole CPU frame); each invocation used `--frames 60 --warmup 20 --trials 3`. The cases were `siblings --siblings 32` (ordered and reversed), `siblings --siblings 128 --pattern reversed`, `siblings --siblings 1200` (all patterns), and `frame --groups 50`. No GPU or real application logic is included.

| Workload | Original | Hash + exact check | Exact scan | Sorted fallback | Hash index, 128 | Hash index, 768 | Hash index, 2048 |
|---|---:|---:|---:|---:|---:|---:|---:|
| 32 ordered | 11.22 | 10.67 | 10.76 | 10.90 | 10.75 | 11.06 | 11.58 |
| 32 reversed | 12.71 | 13.05 | 12.60 | 12.29 | 12.88 | 12.71 | 12.39 |
| 128 reversed | 60.50 | 59.68 | 60.31 | 37.74 | 36.76 | 38.66 | 43.35 |
| 1,200 ordered | 264.58 | 267.13 | 262.75 | 265.87 | 265.36 | 265.89 | 262.19 |
| 1,200 reversed | 6,672.86 | 6,611.69 | 7,611.67 | 466.08 | 371.14 | 373.15 | 387.34 |
| 1,200, all IDs replaced every third frame | 11,252.04 | 11,076.83 | 12,261.30 | 470.60 | 434.35 | 425.88 | 438.92 |
| 1,651 grouped, stable | 430.48 | 445.30 | 428.52 | 441.12 | 440.05 | 436.57 | 444.99 |
| 1,651 grouped, 25% leaf churn | 641.02 | 653.58 | 636.01 | 589.12 | 637.41 | 649.87 | 654.14 |

Exact comparison prevents a numeric hash collision from aliasing distinct component state. The adaptive matcher no longer needs `Element.hash` or `element_hash`; those internals were subsequently removed. A cached-hash reject alone did not address the scan cost. The sorted fallback (built after eight cursor misses, binary search over stable duplicate runs) won on grouped churn, but the hash index won on wide churn and reversal. The 768-probe budget avoids indexing 32-sibling lists and lands close to the 128-probe variant on wide reversal; the small stable-frame differences are within observed run-to-run variation. For 1,200 reversed siblings, build alone was 6,436 → 156 µs; whole-frame ranges were 6,646–6,772 → 369–384 µs. For wide churn, whole-frame ranges were 11,197–11,324 → 415–432 µs. These are synthetic stress cases, not application-wide speedups.

The index is filled only on a cursor miss after that parent has spent its scan budget. It stores exact keys and queues in old sibling order, skipping entries already claimed by cursor matching or memo replay. Extra fixed overhead is 20,000 bytes for probe counters per context, plus lazily allocated map and queue backing that is reused across frames and freed at shutdown.

### Array reconciliation and PxUI's streaming builder

- [Solid main `mapArray`](https://github.com/solidjs/solid/blob/main/packages/signals/src/map.ts) trims equal prefixes and suffixes, fast-paths unchanged lists, tries ordered removal without a map, and has a bounded lookahead path for small moves in large identity-keyed lists. The small-move path falls back when duplicate keys make positional pairing ambiguous. General matching indexes only the changed window.
- [Solid 1.9.16 `mapArray`](https://github.com/solidjs/solid/blob/v1.9.16/packages/solid/src/reactive/array.ts) trims both ends and maps remaining new keys to chains of new positions. The old array consumes those chains in order, preserving occurrence order for duplicates within that window.
- [DOM Expressions `reconcileArrays`](https://github.com/ryansolid/dom-expressions/blob/main/packages/dom-expressions/src/reconcile.js) handles head/tail matches, exhausted-side inserts/removals, and crossed head/tail swaps before building a node-to-position map. Its run-length heuristic is about reducing DOM operations after node identity is known, not deciding which widget gets retained state.

These functions have both complete arrays before matching. PxUI returns typed state from each `element_push`, before the rest of the new siblings have been declared. It already gets the ordered prefix, tail append, and tail removal without an index. Borrowing suffix matching directly would change semantics: old `[A₁, B, A₂]` → new `[B, A]` would keep `A₂` with a suffix match, whereas PxUI keeps `A₁`. A compact array of **old** sibling keys could still be tried as an internal scan optimization, provided it preserves first-unmatched order and checks memo claims. The CLI results below do not justify adding that storage on their own.

### CLI example trace

Used the actual `example/cli` host, with identical commands and `-o:speed -define:PXUI_ENABLE_TRACE=true` across all three builds. CPU 3 on the same host as above; medians of six interleaved invocation means in µs. Figures include startup frames traced by the CLI but not startup outside `app.frame()`. The CLI runs the builders and layout, including layout-time subtrees, without generating renderer commands or submitting GPU work.

| Workload | Original frame | Adaptive, hash field retained | Adaptive, hash field removed | Final `ui()` | Final `Frame End` |
|---|---:|---:|---:|---:|---:|
| Tab 1, stable | 55.07 | 52.72 | 53.66 | 13.06 | 34.87 |
| Tab 3, idle | 30.88 | 31.07 | 31.41 | 4.58 | 22.13 |
| Tab 3, scrolling | 33.79 | 33.84 | 34.49 | 4.73 | 24.33 |

Invocation ranges overlapped on every workload; these traces do not establish a speedup or a regression. A separate diagnostic build traced the fallback and index-build calls: 0, 1, and 12,481 fallback calls respectively; **zero index builds** in all three. The scroll replay moved the virtual row window, but only 11–12 rows were built per frame in that window. As a positive control, the same diagnostic overlay registered two index builds in two measured frames of the 1,200-sibling reversal fixture. Diagnostic timing is not included in the comparison above.

To reproduce, build with `odin build example/cli -o:speed -define:PXUI_ENABLE_TRACE=true -out:build/cli`. All scenarios start with `resize 500 420`. For tab 1, issue `run 2000` then `quit`. For tab 3, issue `mouse 83 18`, `run`, `press`, `run`, `release`, `run 2`, `find Virtual_Stack`, and `mouse 100 170`. Then issue `run 2000` for idle, or repeat `wheel 0 -20`, `run 25`, `wheel 0 20`, `run 25` forty times for scrolling. End with `quit` to flush the trace summary.

### Packed element keys

Moved `(typeid, user_id)` out of `Element` into a fixed slot-indexed array. This changes neither the sibling search nor the duplicate order. The scan still reads the element for the old sibling link and claim flag, so the benchmark measures the combined effect of denser key storage and a smaller `Element` stride, not isolated key lookup or cache misses.

Same trace-enabled `-o:speed` builds and CPU 3 as above. Each synthetic cell is the median of six alternating invocation means (`--frames 60 --warmup 20 --trials 3`). Times are µs; each cell is inline keys → packed keys.

| Workload | Scan: Build / Frame | Sorted: Build / Frame | Hash index: Build / Frame |
|---|---:|---:|---:|
| 1,200 ordered | 43.68 → 44.05 / 259.55 → 256.22 | 42.77 → 44.30 / 257.26 → 259.53 | 44.25 → 44.41 / 263.62 → 260.59 |
| 1,200 reversed | 7,062 → 6,020 / 7,284 → 6,244 | 222.11 → 203.17 / 430.83 → 408.06 | 149.31 → 149.08 / 365.88 → 357.08 |
| 1,200 churn | 11,507 → 10,173 / 11,781 → 10,447 | 197.38 → 189.59 / 435.27 → 422.20 | 174.52 → 174.73 / 418.22 → 408.35 |

The grouped workloads did not show a matching improvement. CLI Tab 1 (`resize 500 420`, `run 5000`, `quit`) was 52.77 → 52.50 µs/frame with overlapping ranges. The clear build-time gains were wide scans (15% reversal, 12% churn) and sorted reversal (9%); the hash fallback's build times were flat.

### Linear scan layout experiment

Compared the current packed `{type, user}` keys with three scratch variants of `scan`: separate type/ID columns (`#soa`); a 16-byte slot row with old next handle, generation and claimed flag (keys stay separate); and a 32-byte slot row that also duplicates the key. Both row variants leave the ordered cursor unchanged. The fallback checks generation in the row and resolves a full `Element` only on a hit, so the comparison captures the combined effect of smaller scan records and avoiding full-element lookup on misses. Rows are snapshotted at frame start, updated on claim and memo replay, and invalidated on destruction. The separate links and combined rows cost 160 KB and 320 KB per context, respectively, in these prototypes.

Odin `dev-2026-12:0cb00f889`, Linux amd64, i5-8265U, CPU 3, `-o:speed`, trace enabled, exact linear fallback in all builds. Median of eight interleaved invocation means in µs; synthetic runs used `--frames 60 --warmup 20 --trials 3`. All variants passed the 63-test suite and the benchmark state assertions.

| Workload / phase | Packed keys baseline | Type/ID columns | Compact links | Compact links + keys |
|---|---:|---:|---:|---:|
| 1,200 ordered / frame | 255.70 | 258.21 | 255.54 | 263.49 |
| 1,200 reversed / build | 6,039.23 | 5,950.52 | 2,048.68 | 2,087.52 |
| 1,200 reversed / frame | 6,257.67 | 6,172.64 | 2,271.59 | 2,309.90 |
| 1,200 churn / build | 10,260.57 | 10,125.28 | 2,793.39 | 2,844.69 |
| 1,651 grouped stable / frame | 424.30 | 417.26 | 424.69 | 427.71 |
| 1,651 grouped churn / build | 267.35 | 271.01 | 228.64 | 231.79 |
| 1,651 grouped churn / frame | 627.62 | 626.12 | 585.76 | 593.43 |
| CLI Tab 1 stable / frame | 52.64 | 52.78 | 53.21 | 53.07 |

Compact links are the strongest candidate for retaining a linear fallback: 66% less build time on wide reversal and 73% less on wide churn. Copying keys into the traversal rows did not improve on separate compact links. The links variant moved some work to Frame Begin (51.55 → 55.03 µs in grouped stable) and showed no stable-CLI gain. This does not change quadratic scan complexity or establish a win for the default hash fallback, which was not tested here. The prototypes were not applied to the engine.

## How to compare cumulative changes

Build the same [`benchmarks/`](../benchmarks/README.md) sources against each engine revision with `-o:speed`. Compare the original revision, the draw-only change, and the combined candidate with the same compiler, affinity and fixture. Alternate execution order, keep phase and whole-frame numbers separate, and record stable and churned cases separately. Use the external test package for memo, cleanup, and allocator correctness; use a real host workload before generalizing the synthetic frame numbers. Hardware cache counters were not collected in these runs.
