package tests

import "core:mem"
import "core:testing"
import px ".."

@(test)
test_memo_replays_draws_without_copying_into_temp_allocator :: proc (t: ^testing.T) {
	px.init()
	defer px.shutdown()

	temp: mem.Tracking_Allocator
	mem.tracking_allocator_init(&temp, context.temp_allocator)
	defer mem.tracking_allocator_destroy(&temp)

	for frame in 0..<4 {
		{
			context.temp_allocator = mem.tracking_allocator(&temp)
			px.frame_begin()
		}
		testing.expect_value(t, temp.total_allocation_count, 0)

		px.size_px({32, 32})
		px.panel_begin()
		px.size_px({32, 32})
		memo_key := frame/2
		color := px.Color{u8(memo_key) + 1, 2, 3, 255}
		changed := px.memo_begin(memo_key)
		testing.expect_value(t, changed, frame%2 == 0)
		if changed {
			px.panel_begin()
			px.size_px({8, 8})
			px.background_color(color)
			px.panel_end()
		}
		px.memo_end(memo_key)
		px.panel_end()
		px.frame_end()

		commands := px.get_draw_commands(context.temp_allocator)
		if testing.expect_value(t, len(commands), 1) {
			testing.expect_value(t, commands[0].dst, px.Rect{{0, 0}, {8, 8}})
			draw, ok := commands[0].var.(px.Draw_Color)
			testing.expect(t, ok)
			testing.expect_value(t, draw, px.Draw_Color(color))
		}
	}
}

@(test)
test_root_memo_reuses_children_across_frames :: proc (t: ^testing.T) {
	px.init()
	defer px.shutdown()

	for frame in 0..<3 {
		px.frame_begin()
		px.size_px({32, 32})
		changed := px.memo_begin(1)
		testing.expect_value(t, changed, frame == 0)
		if changed {
			px.panel_begin()
			px.size_px({8, 8})
			px.background_color({1, 2, 3, 255})
			px.panel_end()
		}
		px.memo_end(1)
		px.frame_end()

		commands := px.get_draw_commands(context.temp_allocator)
		if testing.expect_value(t, len(commands), 1) {
			testing.expect_value(t, commands[0].dst, px.Rect{{0, 0}, {8, 8}})
			draw, ok := commands[0].var.(px.Draw_Color)
			testing.expect(t, ok)
			testing.expect_value(t, draw, px.Draw_Color{1, 2, 3, 255})
		}
	}
}
