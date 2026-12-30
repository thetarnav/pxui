# PXUI

PXUI is a pixel-art focused and Aseprite-inspired Odin UI library. It offers an immediate-mode API, layout, text and texture primitives, and React-like layout/effect hooks used by its built-in components. It can be used with any rendering backend; see `example/` for the Karl2D frontend.

## Pointer input

Call `px.frame_set_input(...)` with `Frame_Input` (time and, for snapshot hosts, wheel and mouse state) **before** calling `px.frame_begin()`. Queue pointer downs, moves, ups, wheel events, and cancellations with `px.pointer_push` between frames. Events are processed in order at `frame_begin` against the last completed layout, so a press targets what was drawn, not the position of the pointer at the end of the frame. Use PxUI coordinates for both positions and deltas. Send `Pointer_Cancel{}` on window focus loss; a captured element that leaves the tree also loses capture without producing a release or click.

The topmost hit element captures the button until release or cancellation. Use `pointer_is_pressed`, `pointer_is_held`, `pointer_delta`, and `pointer_is_released` on that element. `is_pressed` reports a routed down. `is_clicked` (also `pointer_is_clicked`) reports a release only when both the press and release hit that same element. A release outside still goes to the capture owner but does not click. Use `is_click_in` to include clicks on descendants and `is_press_outside` for press-to-dismiss interactions. Use `scrollbar_is_dragging` on a scrollbar or thumb to style it while it owns a drag, even when it is not hovered. `is_released` is scoped to the capture owner; use `mouse_is_released` for the global snapshot. To distinguish multiple transitions of the same kind in one frame, read `pointer_events()` while building the frame instead of using boolean queries.

Use `pointer_capture_button(.Left)` to let a thumb own a press over its decorative descendants. Use `pointer_capture_owner(.Left)` to query the current owner. A parent can opt into `pointer_capture_descendants(.Pan)` while building its subtree. If the host includes `.Pan` in `Pointer_Down.modifiers`, that parent takes the press ahead of its descendants, but not ahead of an overlapping sibling. The binding is host policy; PxUI does not read Space or any other key.

The Karl2D example uses snapshots: it supplies `mouse_pos` and `mouse_down` through `frame_set_input`, without pushing events. PxUI compares each sample with the previous one and still routes a drag to its owner. For example, if the button is up at frame A, you press **and release** it over a button before frame B, and it is up again at frame B, the snapshots are `up → up`: PxUI sees no click. With `pointer_push`, PxUI receives both `Down` and `Up` and reports the click in frame B. Both modes also run through the same headless suite (`make test`). Once `pointer_push` is used, do not mix it with button snapshots.

See [Pointer input and capture](docs/pointer.md) for the routing model, [Performance](docs/performance.md) for benchmark results and storage decisions, and [Contributing](CONTRIBUTING.md) for the public API boundary.

## Overflow and clipping

Elements clip their drawing and descendants to their layout box by default. Call `overflow_visible()`, `overflow(true)`, or `clipping(false)` to omit that element’s box clip for the current frame. `overflow_hidden()`, `overflow_clip()`, `overflow(false)`, and `clipping(true)` restore it. Ancestor clips, the root viewport, and explicit draw scissors still apply. Use an opt-out for intentional paint outside the box; none of these switches changes layout or hit-testing.

## Renderer texture handoff

PxUI does not own renderer textures. A renderer keeps a registry from its own nonzero `Texture_Token` values (`distinct u64`) to backend resources and handles `Draw_Texture` commands. Each command provides an atlas `src` rectangle, a `fit` mode (`.Contain`, `.Cover`, `.Stretch`, `.Repeat`, or `.Fixed`), and a tint. Repeat is expanded into top-left-anchored, clipped `.Fixed` commands by `get_draw_commands`; scaled modes retain their source rectangle for the renderer. `texture_fit_rects(dst, src, fit)` provides backend-neutral centered fit math for `.Contain` and `.Cover` while preserving fractional atlas coordinates.

The built-in font and panel atlas pixels can be uploaded by the renderer:

```odin
font_pixels, font_size := px.default_font_atlas_pixels()
panel_pixels, panel_size := px.panel_atlas_image()
// Upload each borrowed []px.RGBA buffer to the renderer and register its token.
px.set_default_font_texture(font_token)
```

These pixel slices are borrowed, read-only data: do not mutate or free them. Font metrics and text measurement remain available without assigning a font texture token. Pass the panel atlas token to `px.nine_slice` and `px.background_texture` alongside the source rectangle.

## Tracing

Build with `-define:PXUI_ENABLE_TRACE=true` and install a `px.set_trace_hook` before the first frame to receive paired begin/end events. `trace_begin` passes the static label and source location to the hook. `trace_end` closes the innermost scope on the same thread. `trace` pairs both calls automatically at block exit. PxUI does not time the scopes or write a report; with no hook installed, it emits nothing. Clear the hook after all traced work has ended.

The optional `trace/` package aggregates nested scope timings through the host logger. Both example frontends install it when tracing is enabled. Try `odin run example/cli -define:PXUI_ENABLE_TRACE=true`, then enter `run 2` and `quit` to see the summary.

## License

- `pxui` Odin package — [MIT License](./LICENSE.txt)
- [`example/`](./example/) — Public Domain
- [Monogram font](https://datagoblin.itch.io/monogram) — by [Datagoblin](https://datagoblin.itch.io) — [CC0](https://creativecommons.org/publicdomain/zero/1.0)
  - [`assets/monogram.json`](./assets/monogram.json)
