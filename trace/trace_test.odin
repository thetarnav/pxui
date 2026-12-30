#+test
package pxui_trace

import "core:log"
import "core:strings"
import "core:sync"
import "core:testing"
import "core:thread"
import "core:time"

_log_test_mutex: sync.Mutex

@(test)
test_log_aggregates_same_name_beneath_distinct_parents :: proc(t: ^testing.T) {
	sync.mutex_lock(&_log_test_mutex)
	defer sync.mutex_unlock(&_log_test_mutex)
	init()
	defer fini()

	begin("parent-a")
	end()

	begin("parent-b")
	end()

	begin("parent-a")
	begin("shared")
	end()
	end()

	begin("parent-b")
	begin("shared")
	end()
	end()

	assert(_log_find_child(0, "parent-a") >= 0)
	assert(_log_find_child(0, "parent-b") >= 0)
	a := _log_find_child(_log_find_child(0, "parent-a"), "shared")
	b := _log_find_child(_log_find_child(0, "parent-b"), "shared")
	assert(a >= 0 && b >= 0 && a != b)
	assert(_log_nodes[a].parent == _log_find_child(0, "parent-a"))
	assert(_log_nodes[b].parent == _log_find_child(0, "parent-b"))
	assert(_log_nodes[a].runs == 1 && _log_nodes[b].runs == 1)
}

@(test)
test_log_recursive_scopes_count_each_level :: proc(t: ^testing.T) {
	sync.mutex_lock(&_log_test_mutex)
	defer sync.mutex_unlock(&_log_test_mutex)
	init()
	defer fini()

	begin("recursive")
	begin("recursive")
	end()
	end()

	outer_node := _log_find_child(0, "recursive")
	inner_node := _log_find_child(outer_node, "recursive")
	assert(outer_node >= 0 && inner_node >= 0 && outer_node != inner_node)
	assert(_log_nodes[outer_node].runs == 1 && _log_nodes[inner_node].runs == 1)
}

worker_log_repeated :: proc(data: rawptr) {
	count := cast(^int)data
	for _ in 0..<100 {
		begin("shared-worker")
		end()
	}
	sync.atomic_add(count, 1)
}

@(test)
test_log_concurrent_and_repeated_scopes_merge :: proc(t: ^testing.T) {
	sync.mutex_lock(&_log_test_mutex)
	defer sync.mutex_unlock(&_log_test_mutex)
	init()
	defer fini()

	completed: int
	threads: [4]^thread.Thread
	for i in 0..<len(threads) {
		threads[i] = thread.create_and_start_with_data(&completed, worker_log_repeated)
	}
	for worker in threads {
		thread.join(worker)
		thread.destroy(worker)
	}

	node := _log_find_child(0, "shared-worker")
	assert(node >= 0 && _log_nodes[node].runs == 400)
	assert(completed == 4)
}

@(test)
test_log_timing_stddev_uses_population_spread :: proc(t: ^testing.T) {
	node: Log_Node
	_log_record_duration(&node, time.Duration(1) * time.Millisecond)
	_log_record_duration(&node, time.Duration(2) * time.Millisecond)
	_log_record_duration(&node, time.Duration(3) * time.Millisecond)

	testing.expect_value(t, node.runs, 3)
	testing.expect_value(t, _log_stddev(node), time.Duration(816_496))
}

@(test)
test_log_emits_one_multiline_summary :: proc (t: ^testing.T) {
	sync.mutex_lock(&_log_test_mutex)
	defer sync.mutex_unlock(&_log_test_mutex)

	Capture :: struct {
		calls: int,
		has_hierarchy: bool,
	}
	capture: Capture
	{
		context.logger = log.Logger{
			data = &capture,
			lowest_level = .Info,
			procedure = proc (data: rawptr, level: log.Level, text: string, options: log.Options, location := #caller_location) {
				c := cast(^Capture)data
				c.calls += 1
				c.has_hierarchy = level == .Info && strings.contains(text, "\nparent avg=") &&
					strings.contains(text, "\n  child avg=") && strings.contains(text, "stddev=") && strings.contains(text, "runs=1")
			},
		}

		init()
		begin("parent")
		begin("child")
		end()
		end()
		fini()
	}

	testing.expect_value(t, capture.calls, 1)
	testing.expect(t, capture.has_hierarchy)
}

@(test)
test_log_default_scope_is_safe_outside_lifecycle :: proc(t: ^testing.T) {
	sync.mutex_lock(&_log_test_mutex)
	defer sync.mutex_unlock(&_log_test_mutex)

	begin("not-active")
	end()
	init()
	fini()
	begin("not-active")
	end()
}

@(test)
test_log_deep_scopes_unwind_to_root :: proc (t: ^testing.T) {
	sync.mutex_lock(&_log_test_mutex)
	defer sync.mutex_unlock(&_log_test_mutex)
	init()
	defer {
		context.logger.lowest_level = .Warning
		fini()
	}

	for _ in 0..<80 do begin("nested")
	for _ in 0..<80 do end()
	begin("root again")
	end()

	parent := 0
	for _ in 0..<80 {
		parent = _log_find_child(parent, "nested")
		if !testing.expect(t, parent > 0) do return
		testing.expect_value(t, _log_nodes[parent].runs, 1)
	}
	testing.expect(t, _log_find_child(0, "root again") > 0)
}
