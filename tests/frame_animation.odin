package tests

import "core:testing"
import px ".."

@(test)
test_memo_replays_transition_and_regular_build_resets_it :: proc (t: ^testing.T) {
	Node :: struct {}
	px.init()
	defer px.shutdown()

	h: px.Element_Handle
	expected := [?]int{10, 10, 20, 40}
	for frame in 0..<len(expected) {
		px.frame_set_input({time=frame*50})
		px.frame_begin()
		px.size_px({100, 100})
		// Offset the replayed animation record in the new frame's buffer.
		if frame == 2 {
			px.element_push(Node, id=1)
			px.transition(.width, time=500, ease=.Linear)
			px.element_pop()
		}
		key := min(frame, 1) if frame < 3 else 2
		if px.memo_begin(key) {
			px.element_push(Node)
			h = px.element_curr()
			px.size_px({10 if frame == 0 else 30 if frame == 1 else 40, 10})
			if frame < 3 do px.transition(.width, time=100, ease=.Linear)
			px.element_pop()
		}
		px.memo_end(key)
		px.frame_end()
		testing.expect_value(t, px.element_bounds_axis(h, .X), expected[frame])
	}
}

@(test)
test_exit_animation_survives_multiple_frame_rollovers :: proc (t: ^testing.T) {
	Node :: struct {}
	px.init()
	defer px.shutdown()

	h: px.Element_Handle
	for frame in 0..<5 {
		px.frame_set_input({time=frame*100})
		px.frame_begin()
		px.size_px({100, 100})
		if frame == 0 {
			px.element_push(Node)
			h = px.element_curr()
			px.size_px({30, 10})
			px.animate_exit(.width, 10)
			px.element_pop()
		}
		px.frame_end()
		_, alive := px.element_get(h)
		if testing.expect(t, alive) {
			expected := [5]int{30, 30, 20, 10, 10}
			testing.expect_value(t, px.element_bounds_axis(h, .X), expected[frame])
		}
	}
	px.frame_set_input({time=500})
	px.frame_begin()
	px.frame_end()
	_, alive := px.element_get(h)
	testing.expect(t, !alive)
}
