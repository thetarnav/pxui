# Contributing to PxUI

## Built-in components use the public API

Components in `input.odin`, `layout.odin`, `virtual.odin`, and `text.odin` are examples of what an application can build on top of PxUI. An application should be able to reimplement them in another package without copying engine code or reaching into PxUI internals.

- Use public procedures for layout, drawing, element traversal, and input. Public element handles and read-only identity/debug metadata are fine; do not read or write element layout links, flags, capture fields, or previous-frame storage directly.
- Keep component-owned state in the component's own struct, accessed via `element_push`, `element_state`, and related procedures. Do not read or mutate `ctx` from component code. The same applies to the host input path: submit a frame with `frame_set_input` and use the pointer procedures, not context fields.
- When the public API cannot express a component's behavior, add the smallest reusable primitive to the engine. Document when it can be called and what it returns. Use that same primitive in the built-in component. Do not expose a raw context field as the workaround.
- Add behavior tests in the external `tests` package. Exercise the API as a caller would, including styling descendants in drag fixtures and testing both inside and outside release. Run `make check test`; the test target runs serially because the UI context is package-global.

See [Pointer input and capture](docs/pointer.md) for a worked example of this boundary.

## Nested submodules

`bmfont/` and `atlas-builder/` are Git submodules. When changing one of their revisions, commit the updated gitlink in PxUI. Downstream repositories that pin PxUI (Origami uses it at `pxui/`) must then update and commit their PxUI gitlink.
