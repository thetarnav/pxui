package tests

import "core:testing"

import px ".."

@(test)
test_external_texture_background_emits_one_fill_sized_command :: proc (t: ^testing.T) {
	scope_layout_test({120, 80})
	px.panel_begin()
	px.size_px({60, 40})
	px.clip_outside()
	px.background_external_texture(0x1234, {320, 180})
	px.panel_end()
	px.frame_end()

	commands := px.get_draw_commands(context.temp_allocator)
	testing.expect_value(t, len(commands), 3)
	_, has_clip := commands[0].var.(px.Draw_Scissor)
	testing.expect(t, has_clip, "the element clip should precede its background image")
	external, has_external := commands[1].var.(px.Draw_External_Texture)
	testing.expect(t, has_external, "the external image should remain in the element draw stream")
	if has_external {
		testing.expect_value(t, commands[1].dst.size, px.Vec2i{60, 40})
		testing.expect_value(t, external.token, uintptr(0x1234))
		testing.expect_value(t, external.size, px.Vec2i{320, 180})
		testing.expect_value(t, external.fit, px.Texture_Fit.Contain)
	}
	reset, has_reset := commands[2].var.(px.Draw_Scissor)
	testing.expect(t, has_reset && reset.reset, "the element clip should be restored after its background")
}
