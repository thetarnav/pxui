# PXUI

PXUI is a pixel-art focused and Aseprite-inspired Odin UI library. It offers an immediate-mode API, layout, text and texture primitives, and React-like layout/effect hooks used by its built-in components. It can be used with any rendering backend; see `example/` for the Karl2D frontend.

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

## License

- `pxui` Odin package — [MIT License](./LICENSE.txt)
- [`example/`](./example/) — Public Domain
- [Monogram font](https://datagoblin.itch.io/monogram) — by [Datagoblin](https://datagoblin.itch.io) — [CC0](https://creativecommons.org/publicdomain/zero/1.0)
  - [`assets/monogram.json`](./assets/monogram.json)
