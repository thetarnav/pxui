package tests

import "core:testing"

import px ".."

@(test)
test_scissor_culls_outside_draws_but_preserves_child_overflow :: proc (t: ^testing.T) {
	scope_layout_test({120, 80})
	{px.panel_begin()
		px.size_px({20, 20})
		px.clip_outside()
		{px.panel_begin()
			px.position_absolute()
			px.left(100)
			px.top(0)
			px.size_px({10, 10})
			px.overflow_visible()
			px.draw_color({pos={-100, 0}, size={10, 10}}, {255, 0, 0, 255})
			px.panel_end()
		}
		{px.panel_begin()
			px.position_absolute()
			px.left(100)
			px.top(12)
			px.size_px({10, 10})
			px.background_color({0, 255, 0, 255})
			px.panel_end()
		}
		px.panel_end()
	}
	px.frame_end()

	commands := px.get_draw_commands(context.temp_allocator)
	colors := 0
	for cmd in commands {
		if _, ok := cmd.var.(px.Draw_Color); ok do colors += 1
	}
	testing.expect_value(t, colors, 1)
	testing.expect_value(t, len(commands), 1)
	testing.expect_value(t, commands[0].dst, px.Rect{{0, 0}, {10, 10}})
}

@(test)
test_offscreen_overflow_parent_can_draw_visible_child_within_viewport :: proc (t: ^testing.T) {
	scope_layout_test({120, 80})
	{px.panel_begin()
		px.position_absolute()
		px.left(140)
		px.size_px({10, 10})
		px.clipping(false)
		{px.panel_begin()
			px.position_absolute()
			px.left(-25)
			px.size_px({10, 10})
			px.background_color({255, 0, 0, 255})
			px.panel_end()
		}
		px.panel_end()
	}
	px.frame_end()

	commands := px.get_draw_commands(context.temp_allocator)
	if testing.expect_value(t, len(commands), 3) {
		_, clipped := commands[0].var.(px.Draw_Scissor)
		testing.expect(t, clipped)
		testing.expect_value(t, commands[0].dst, px.Rect{{115, 0}, {5, 10}})
		testing.expect_value(t, commands[1].dst, px.Rect{{115, 0}, {10, 10}})
	}
}

@(test)
test_overflow_aliases_can_restore_clipping :: proc (t: ^testing.T) {
	scope_layout_test({120, 80})
	{px.panel_begin()
		px.size_px({10, 10})
		px.overflow(true)
		px.overflow_hidden()
		px.draw_color({pos={15, 0}, size={5, 5}}, {255, 0, 0, 255})
		px.panel_end()
	}
	{px.panel_begin()
		px.size_px({10, 10})
		px.overflow_visible()
		px.overflow_clip()
		px.draw_color({pos={15, 0}, size={5, 5}}, {255, 0, 0, 255})
		px.panel_end()
	}
	px.frame_end()
	testing.expect_value(t, len(px.get_draw_commands(context.temp_allocator)), 0)
}

@(test)
test_empty_effective_clip_drops_the_group :: proc (t: ^testing.T) {
	scope_layout_test({120, 80})
	{px.panel_begin()
		px.size_px({20, 20})
		px.clip_outside()
		{px.panel_begin()
			px.position_absolute()
			px.left(100)
			px.top(0)
			px.size_px({10, 10})
			px.opacity(0.5)
			px.clip_outside()
			{px.panel_begin()
				px.position_absolute()
				px.left(-100)
				px.top(0)
				px.size_px({10, 10})
				px.background_color({255, 0, 0, 255})
				px.panel_end()
			}
			px.panel_end()
		}
		px.background_color({0, 255, 0, 255})
		px.panel_end()
	}
	px.frame_end()

	commands := px.get_draw_commands(context.temp_allocator)
	testing.expect_value(t, len(commands), 1)
}

@(test)
test_nested_scissor_reentry_restores_outer_clip :: proc (t: ^testing.T) {
	scope_layout_test({120, 80})
	{px.panel_begin()
		px.size_px({20, 20})
		px.clip_outside()
		{px.panel_begin()
			px.position_absolute()
			px.left(5)
			px.top(0)
			px.size_px({10, 10})
			px.clip_outside()
			px.draw_color({size={12, 12}}, {255, 0, 0, 255})
			px.panel_end()
		}
		{px.panel_begin()
			px.position_absolute()
			px.left(1)
			px.top(12)
			px.size_px({5, 5})
			px.background_color({0, 255, 0, 255})
			px.panel_end()
		}
		px.panel_end()
	}
	px.frame_end()

	commands := px.get_draw_commands(context.temp_allocator)
	testing.expect_value(t, len(commands), 5)
	if len(commands) == 5 {
		testing.expect_value(t, commands[0].dst, px.Rect{{5, 0}, {10, 10}})
		testing.expect_value(t, commands[1].dst, px.Rect{{5, 0}, {12, 12}})
		testing.expect_value(t, commands[2].dst, px.Rect{{1, 12}, {5, 5}})
		testing.expect_value(t, commands[3].dst, px.Rect{{1, 12}, {5, 5}})
		reset, ok := commands[4].var.(px.Draw_Scissor)
		testing.expect(t, ok && reset.reset, "scissor should reset at the end of replay")
	}
}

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
test_opacity_layer_bounds_include_offset_draws :: proc (t: ^testing.T) {
	scope_layout_test({100, 80})
	{px.panel_begin()
		px.size_px({60, 40})
		px.position_absolute()
		px.left(13)
		px.top(9)
		px.opacity(0.5)
		px.background_color({255, 0, 0, 255})
		px.panel_end()
	}
	px.frame_end()

	commands := px.get_draw_commands(context.temp_allocator)
	for cmd in commands {
		if layer, ok := cmd.var.(px.Draw_Layer); ok && layer.opacity < 1 {
			testing.expect_value(t, layer.bounds, px.Rect{{13, 9}, {60, 40}})
			return
		}
	}
	testing.expect(t, false, "expected opacity layer command")
}

@(test)
test_nested_opacity_layer_bounds_track_visible_content :: proc (t: ^testing.T) {
	scope_layout_test({120, 80})
	{px.panel_begin()
		px.size_px({90, 60})
		px.position_absolute()
		px.left(7)
		px.top(4)
		px.opacity(0.5)
		{px.panel_begin()
			px.size_px({30, 20})
			px.position_absolute()
			px.left(11)
			px.top(8)
			px.opacity(0.5)
			px.background_color({255, 0, 0, 255})
			px.panel_end()
		}
		px.panel_end()
	}
	px.frame_end()

	commands := px.get_draw_commands(context.temp_allocator)
	found := 0
	for cmd in commands {
		if layer, ok := cmd.var.(px.Draw_Layer); ok && layer.opacity < 1 {
			testing.expect_value(t, layer.bounds, px.Rect{{18, 12}, {30, 20}})
			found += 1
		}
	}
	testing.expect_value(t, found, 2)
}

@(test)
test_opacity_layer_bounds_intersect_active_scissor :: proc (t: ^testing.T) {
	scope_layout_test({100, 80})
	{px.panel_begin()
		px.size_px({20, 20})
		px.position_absolute()
		px.left(10)
		px.top(10)
		px.clip_outside()
		{px.panel_begin()
			px.size_px({20, 12})
			px.position_absolute()
			px.left(15)
			px.opacity(0.5)
			px.background_color({255, 0, 0, 255})
			px.panel_end()
		}
		px.panel_end()
	}
	px.frame_end()

	commands := px.get_draw_commands(context.temp_allocator)
	for cmd in commands {
		if layer, ok := cmd.var.(px.Draw_Layer); ok && layer.opacity < 1 {
			testing.expect_value(t, layer.bounds, px.Rect{{25, 10}, {5, 12}})
			return
		}
	}
	testing.expect(t, false, "expected opacity layer command")
}

@(test)
test_opacity_layer_bounds_clip_draw_overflow_by_default :: proc (t: ^testing.T) {
	scope_layout_test({100, 80})
	{px.panel_begin()
		px.size_px({20, 20})
		px.position_absolute()
		px.left(13)
		px.top(9)
		px.opacity(0.5)
		px.draw_color({pos={-5, -3}, size={40, 30}}, {255, 0, 0, 255})
		px.panel_end()
	}
	px.frame_end()

	commands := px.get_draw_commands(context.temp_allocator)
	for cmd in commands {
		if layer, ok := cmd.var.(px.Draw_Layer); ok && layer.opacity < 1 {
			testing.expect_value(t, layer.bounds, px.Rect{{13, 9}, {20, 20}})
			return
		}
	}
	testing.expect(t, false, "expected opacity layer command")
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
