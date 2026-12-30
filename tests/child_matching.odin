package tests

import "core:testing"
import px ".."

@(test)
test_reordered_duplicate_children_reuse_first_unmatched_state :: proc (t: ^testing.T) {
	State :: distinct int
	px.init()
	defer px.shutdown()

	px.frame_begin()
	for id, i in ([?]u64{1, 2, 1, 3}) {
		px.element_push(State, id)^ = State(i+1)
		px.element_pop()
	}
	px.frame_end()

	px.frame_begin()
	expected := [?]State{4, 1, 2, 3, 0}
	for id, i in ([?]u64{3, 1, 2, 1, 1}) {
		state := px.element_push(State, id)
		testing.expect_value(t, state^, expected[i])
		px.element_pop()
	}
	px.frame_end()
}

@(test)
test_child_matching_skips_duplicate_replayed_by_memo :: proc (t: ^testing.T) {
	State :: distinct int
	px.init()
	defer px.shutdown()

	memo_child, explicit_child: px.Element_Handle
	for frame in 0..<3 {
		px.frame_begin()
		if px.memo_begin(1) {
			testing.expect_value(t, frame, 0)
			px.element_push(State, 1)^ = 10
			memo_child = px.element_curr()
			px.element_pop()
		}
		px.memo_end(1)
		state := px.element_push(State, 1)
		testing.expect_value(t, state^, 0 if frame == 0 else 20)
		current: px.Element_Handle = px.element_curr()
		testing.expect(t, current != memo_child)
		if frame == 0 do explicit_child = current
		testing.expect_value(t, current, explicit_child)
		state^ = 20
		px.element_pop()
		px.frame_end()

		_, memo_ok := px.element_get(memo_child)
		_, explicit_ok := px.element_get(explicit_child)
		if testing.expect(t, memo_ok && explicit_ok) {
			testing.expect_value(t, px.element_state(State, memo_child)^, 10)
			testing.expect_value(t, px.element_state(State, explicit_child)^, 20)
		}
	}
}
