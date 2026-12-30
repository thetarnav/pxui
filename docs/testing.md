# Layout testing

## Initial rules

- Keep tests separated by scope: core solver behavior belongs in `tests/core.odin`; built-in layout components belong in `tests/layout.odin`.
- Keep `tests/core.odin` on raw element/sizing/layout primitives, without pre-written components. `tests/layout.odin` should exercise the actual component API, one component per test.
- Build nodes with the scoped `test_node` helper and raw callbacks where needed; use explicit blocks to make the tree structure visible.
- Do not change library behavior or weaken an expected result to make a failing test pass. Preserve unexpected solver/component behavior as a failing case for review.
- Keep test setup deterministic: initialize a fixed root size, build one frame, call `frame_end`, inspect the resulting tree, and shut down the context.
- `pxui` currently stores its UI context in a package global. Keep the Odin test runner at one thread (`ODIN_TEST_THREADS=1`) so tests cannot race over that state.

## Chosen approach

`tests/setup.odin` owns the small test-node state, `test_node` scoped builder, fixed-root setup, geometry-tree dumper, and diff-based assertion. `tests/core.odin` contains only `@(test)` procedures (with each test's raw callbacks declared locally). The node builder is void-returning and uses `@(deferred_none=test_node_end)`, so explicit lexical blocks show the element tree and automatically pop the current element at scope exit.

After `frame_end`, a test helper recursively dumps each node's name/type, screen position, box size, and outer bounds. Test nodes use their short labels; other element types are written with `runtime.write_typeid`. Each case compares this readable tree against an Odin raw multiline expected tree and prints a `core:diff` unified diff on mismatch. Small ASCII sketches above the tests make the arrangement easy to picture.

The core suite in `tests/core.odin` covers:

1. Fixed sizing, margins/padding, and relative position/origin placement.
2. Content-derived sizing with raw per-axis callbacks.
3. Subtree creation with `Fill` and fractional sizing.
4. A content-width column that fills parent height and positions a Fill-width child.
5. Content width constrained by min/max, with children whose widths fill their parent.
6. A paragraph-like cross-axis dependency: Fill width determines content height.
7. Children with `Fill` width and `min=Content` grow a content-sized parent, then resolve to that parent width.

The component suite in `tests/layout.odin` has one test for each layout component: Stack, Flex, Rect_Cut, Masonry, Scroll_Area, Scrollbar, and Scrollbar_Thumb. Tests for core solver behavior still avoid built-in components; component tests intentionally call the real public component API.

The solver treats cross-axis callback dependencies as requirements on both the element and its layout children, so callbacks receive current-frame child bounds instead of prior-frame fallbacks. Content-sized parents also account for the intrinsic lower bound of top-down children (such as `Fill` with `min=Content`) before resolving their final Fill size.

This remains a small integration-style layer around the real frame lifecycle, rather than isolated tests of private sizing helpers.

## Running

```sh
make test
make test-verbose
make test-one TEST_NAME=tests.test_fixed_size_and_relative_placement
```

The `test` targets run `odin test tests` with one runner thread and fail-on-bad-memory enabled. `test-verbose` disables the animated progress display and includes debug symbols.

When invoking Odin directly, use:

```sh
odin test tests -define:ODIN_TEST_THREADS=1 -define:ODIN_TEST_FAIL_ON_BAD_MEMORY=true
```

## Initial thoughts / limitations

- The current dumper reports stable labels/type names and geometry, but omits handles and source locations.
- The tests exercise one frame per fresh context. Multi-frame identity/reconciliation, removal, and scroll-input/effect behavior are not covered yet.
- Intrinsic bounds for top-down children are measured recursively from descendant extents and `Content`/pixel min/max constraints. Custom layout callbacks are not run as a separate intrinsic-measure pass, so a Fill child whose intrinsic lower bound depends on a custom callback remains a limitation.
- Core tests use only test-local raw callbacks; `tests/layout.odin` invokes the component under test.
- The Makefile test targets run the suite from `tests/`.
