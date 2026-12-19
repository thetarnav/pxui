package pxui

import "base:runtime"
import "./bmfont"

Font :: bmfont.Font

@private default_font:       Font
@private default_font_atlas: bmfont.Atlas
@private default_font_token: Texture_Token

// Returns the default font by value. Its backing data is borrowed and read-only.
get_default_font :: proc () -> Font {return default_font}

get_default_font_texture :: proc () -> Texture_Token {return default_font_token}

// Returns borrowed built-in font pixels. Do not mutate or free them.
default_font_atlas_pixels :: proc () -> (pixels: []RGBA, size: Vec2i) {
	return default_font_atlas.pixels, Vec2i(default_font_atlas.size)
}

set_default_font_texture :: proc (token: Texture_Token) {
	default_font_token = token
}

@(init, private)
init_default_font :: proc "contextless" () {
	context = runtime.default_context()
	default_font, default_font_atlas, _ = bmfont.load_json_bytestream(#load("./assets/monogram.json", string))
	default_font.spacing = 1
}

@(fini, private)
fini_default_font :: proc "contextless" () {
	context = runtime.default_context()
	bmfont.destroy_font(default_font)
	delete(default_font_atlas.pixels)
}
