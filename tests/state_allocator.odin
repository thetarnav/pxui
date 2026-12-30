package tests

import "core:mem"
import "core:testing"
import px ".."

@(test)
test_element_state_uses_init_allocator_and_survives_until_cleanup :: proc (t: ^testing.T) {
	State :: struct { value: int, cleanup_called: ^bool }
	owner: mem.Tracking_Allocator
	mem.tracking_allocator_init(&owner, context.allocator)
	defer mem.tracking_allocator_destroy(&owner)

	px.init(mem.tracking_allocator(&owner))
	px.frame_begin()
	state := px.element_push(State, 1)
	state.value = 42
	cleanup_called: bool
	state.cleanup_called = &cleanup_called
	px.cleanup(proc () {
		s := px.element_state(State)
		assert(s.value == 42)
		s.cleanup_called^ = true
	})
	px.element_pop()
	px.frame_end()

	px.frame_begin()
	px.frame_end()
	testing.expect(t, cleanup_called)
	px.shutdown()
	testing.expect_value(t, owner.current_memory_allocated, 0)
}
