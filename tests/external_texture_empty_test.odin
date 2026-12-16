package tests

import "core:testing"

import px ".."

@(test)
test_external_texture_background_ignores_zero_tokens_and_empty_sources :: proc (t: ^testing.T) {
	scope_layout_test({120, 80})
	px.background_external_texture(0, {320, 180})
	px.background_external_texture(0x1234, {0, 180})
	px.frame_end()

	commands := px.get_draw_commands(context.temp_allocator)
	testing.expect_value(t, len(commands), 0)
}
