package tests

import "core:testing"

import px ".."

@(test)
test_repeat_texture_expands_to_top_left_clipped_tiles :: proc (t: ^testing.T) {
	scope_layout_test({120, 80})
	px.panel_begin()
	px.size_px({7, 5})
	px.background_texture(0x1234, {{10, 20}, {3, 2}})
	px.panel_end()
	px.frame_end()

	commands := px.get_draw_commands(context.temp_allocator)
	testing.expect_value(t, len(commands), 9)
	want_dst := [9]px.Rect{{{0, 0}, {3, 2}}, {{3, 0}, {3, 2}}, {{6, 0}, {1, 2}}, {{0, 2}, {3, 2}}, {{3, 2}, {3, 2}}, {{6, 2}, {1, 2}}, {{0, 4}, {3, 1}}, {{3, 4}, {3, 1}}, {{6, 4}, {1, 1}}}
	want_src := [9]px.Rect{{{10, 20}, {3, 2}}, {{10, 20}, {3, 2}}, {{10, 20}, {1, 2}}, {{10, 20}, {3, 2}}, {{10, 20}, {3, 2}}, {{10, 20}, {1, 2}}, {{10, 20}, {3, 1}}, {{10, 20}, {3, 1}}, {{10, 20}, {1, 1}}}
	for i in 0..<9 {
		tex, ok := commands[i].var.(px.Draw_Texture)
		testing.expect(t, ok, "repeat should emit opaque texture commands")
		if ok {
			testing.expect_value(t, commands[i].dst, want_dst[i])
			testing.expect_value(t, tex.src, want_src[i])
			testing.expect_value(t, tex.fit, px.Texture_Fit.Fixed)
			testing.expect_value(t, tex.token, px.Texture_Token(0x1234))
		}
	}
}

@(test)
test_fixed_texture_is_top_left_and_clipped :: proc (t: ^testing.T) {
	dst, src, ok := px.texture_fit_rects({{5, 6}, {2, 1}}, {{10, 20}, {8, 4}}, .Fixed)
	testing.expect(t, ok, "valid fixed rects should fit")
	testing.expect_value(t, dst, px.Rectf{{5, 6}, {2, 1}})
	testing.expect_value(t, src, px.Rectf{{10, 20}, {2, 1}})
}

@(test)
test_fixed_texture_command_clips_source_at_top_left :: proc (t: ^testing.T) {
	scope_layout_test({120, 80})
	px.panel_begin()
	px.size_px({2, 1})
	px.background_texture(0x1234, {{10, 20}, {8, 4}}, .Fixed)
	px.panel_end()
	px.frame_end()

	commands := px.get_draw_commands(context.temp_allocator)
	testing.expect_value(t, len(commands), 1)
	if len(commands) == 1 {
		tex, ok := commands[0].var.(px.Draw_Texture)
		testing.expect(t, ok, "fixed should remain a texture draw")
		if ok {
			testing.expect_value(t, commands[0].dst, px.Rect{{0, 0}, {2, 1}})
			testing.expect_value(t, tex.src, px.Rect{{10, 20}, {2, 1}})
			testing.expect_value(t, tex.fit, px.Texture_Fit.Fixed)
		}
	}
}
@(test)
test_scaled_texture_fit_preserves_fractional_atlas_coordinates :: proc (t: ^testing.T) {
	dst, src, ok := px.texture_fit_rects({{0, 0}, {100, 100}}, {{10.25, 20.5}, {200, 100}}, .Contain)
	testing.expect(t, ok, "valid scaled rects should fit")
	testing.expect_value(t, dst, px.Rectf{{0, 25}, {100, 50}})
	testing.expect_value(t, src, px.Rectf{{10.25, 20.5}, {200, 100}})
}

@(test)
test_default_font_uses_assigned_opaque_texture_token :: proc (t: ^testing.T) {
	scope_layout_test({120, 80})
	px.set_default_font_texture(0x5678)
	px.text("A")
	px.frame_end()

	commands := px.get_draw_commands(context.temp_allocator)
	testing.expect(t, len(commands) > 0, "assigned font token should produce glyph draws")
	if len(commands) > 0 {
		font_draw, ok := commands[0].var.(px.Draw_Texture)
		testing.expect(t, ok, "glyph should use the unified texture command")
		if ok {
			testing.expect_value(t, font_draw.token, px.Texture_Token(0x5678))
			testing.expect_value(t, font_draw.fit, px.Texture_Fit.Fixed)
		}
	}
}
