package tests

import "core:testing"
import px ".."

@(test)
test_colliding_sibling_hashes_keep_separate_state :: proc (t: ^testing.T) {
	A :: distinct int
	B :: distinct int
	// The numeric hash starts with XOR. Swap the type values into the
	// user IDs to produce equal hashes for two different keys.
	a_id := transmute(u64)typeid_of(B)
	b_id := transmute(u64)typeid_of(A)
	testing.expect(t, a_id != b_id && a_id != 0 && b_id != 0)
	px.init()
	defer px.shutdown()

	px.frame_begin()
	px.element_push(A, a_id)^ = 11
	a: px.Element_Handle = px.element_curr()
	px.element_pop()
	px.element_push(B, b_id)^ = 22
	b: px.Element_Handle = px.element_curr()
	px.element_pop()
	px.frame_end()

	px.frame_begin()
	state_b := px.element_push(B, b_id)
	testing.expect_value(t, px.element_curr().handle, b)
	testing.expect_value(t, state_b^, B(22))
	px.element_pop()
	state_a := px.element_push(A, a_id)
	testing.expect_value(t, px.element_curr().handle, a)
	testing.expect_value(t, state_a^, A(11))
	px.element_pop()
	px.frame_end()
}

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

@(test)
test_wide_reorder_preserves_duplicate_and_replayed_state :: proc (t: ^testing.T) {
	State :: distinct int
	Count :: 256
	px.init()
	defer px.shutdown()

	replayed, first, second: px.Element_Handle
	for frame in 0..<2 {
		px.frame_begin()
		for i in 1..=(Count-frame) {
			// Leave the first old child unmatched in frame 2, forcing
			// the duplicate lookups below through the fallback too.
			id := i if frame == 0 else Count+1-i
			state := px.element_push(State, id)
			testing.expect_value(t, state^, 0 if frame == 0 else State(id))
			state^ = State(id)
			px.element_pop()
		}
		if px.memo_begin(1) {
			testing.expect_value(t, frame, 0)
			px.element_push(State)^ = -1
			replayed = px.element_curr()
			px.element_pop()
		}
		px.memo_end(1)

		state := px.element_push(State)
		if frame == 0 do first = px.element_curr()
		testing.expect_value(t, px.element_curr().handle, first)
		testing.expect_value(t, state^, 0 if frame == 0 else -2)
		state^ = -2
		px.element_pop()

		state = px.element_push(State)
		if frame == 0 do second = px.element_curr()
		testing.expect_value(t, px.element_curr().handle, second)
		testing.expect_value(t, state^, 0 if frame == 0 else -3)
		state^ = -3
		px.element_pop()

		if frame == 1 {
			testing.expect_value(t, px.element_push(State)^, 0)
			px.element_pop()
		}
		px.frame_end()
		testing.expect_value(t, px.element_state(State, replayed)^, -1)
	}
}
