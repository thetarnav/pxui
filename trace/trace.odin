package pxui_trace

import "base:runtime"
import "core:fmt"
import "core:log"
import "core:math"
import "core:strings"
import "core:sync"
import "core:time"

@(private) Scope :: struct {
	node:   int,
	parent: int,
	start:  time.Tick,
}

@(private) Log_Key :: struct {
	parent: int,
	name:   rawptr,
}

@(private) Log_Node :: struct {
	parent:       int,
	name:         string,
	first_child:  int,
	next_sibling: int,
	total:        time.Duration,
	min:          time.Duration,
	max:          time.Duration,
	runs:         int,
	mean:         f64,
	m2:           f64,
}

@(private) _log_mutex: sync.Mutex
@(private) _log_nodes: [dynamic]Log_Node
@(private) _log_by_key: map[Log_Key]int
@(private) _log_initialized: bool

@(private) Inline_Depth :: 32
@(private, thread_local) _log_stack: struct {
	current_node: int,
	depth:        int,
	inline:       [Inline_Depth]Scope,
	overflow:     [dynamic]Scope,
}

// Initialize before starting tracing workers. Persistent storage uses allocator.
init :: proc (allocator := context.allocator) {
	assert(!_log_initialized)
	_log_nodes = make([dynamic]Log_Node, 0, allocator=allocator)
	_log_by_key = make(map[Log_Key]int, allocator=allocator)
	append(&_log_nodes, Log_Node{}) // Node zero is the synthetic root.
	_log_initialized = true
}

// Flush the summary after all scopes have ended and tracing workers have joined.
fini :: proc () {
	if !_log_initialized do return
	_log_initialized = false
	_log_report()
	delete(_log_by_key)
	delete(_log_nodes)
	_log_nodes = nil
	assert(_log_stack.depth == 0)
}

// Start a scope with a static label. End nested scopes in LIFO order on this thread.
begin :: proc (label: string, loc := #caller_location) {
	if !_log_initialized do return
	name := label if label != "" else loc.procedure

	parent := _log_stack.current_node
	sync.mutex_lock(&_log_mutex)
	key := Log_Key{parent=parent, name=raw_data(name)}
	node, exists := _log_by_key[key]
	if !exists {
		node = len(_log_nodes)
		next_sibling := _log_nodes[parent].first_child
		append(&_log_nodes, Log_Node{parent=parent, name=name, next_sibling=next_sibling})
		_log_nodes[parent].first_child = node
		_log_by_key[key] = node
	}
	sync.mutex_unlock(&_log_mutex)

	scope := Scope{node=node, parent=parent, start=time.tick_now()}
	if _log_stack.depth < Inline_Depth {
		_log_stack.inline[_log_stack.depth] = scope
	} else {
		if _log_stack.overflow.allocator.procedure == nil {
			_log_stack.overflow = make([dynamic]Scope, runtime.default_allocator())
		}
		append(&_log_stack.overflow, scope)
	}
	_log_stack.depth += 1
	_log_stack.current_node = node
}

@(private) _log_record_duration :: proc(node: ^Log_Node, elapsed: time.Duration) {
	node.total += elapsed
	node.runs += 1
	node.max = max(node.max, elapsed)
	node.min = elapsed if node.runs == 1 || elapsed < node.min else node.min

	// Welford's online algorithm keeps inclusive timing spread in constant space.
	x := f64(elapsed)
	delta := x - node.mean
	node.mean += delta / f64(node.runs)
	node.m2 += delta * (x - node.mean)
}

@(private) _log_stddev :: proc(node: Log_Node) -> time.Duration {
	if node.runs == 0 do return 0
	return time.Duration(math.sqrt(node.m2 / f64(node.runs)))
}

end :: proc () {
	if _log_stack.depth == 0 do return
	_log_stack.depth -= 1
	scope: Scope
	if _log_stack.depth < Inline_Depth {
		scope = _log_stack.inline[_log_stack.depth]
	} else {
		scope = pop(&_log_stack.overflow)
	}
	elapsed := time.tick_since(scope.start) // Stop before taking the shared lock.
	if _log_stack.depth == Inline_Depth && _log_stack.overflow.allocator.procedure != nil {
		delete(_log_stack.overflow)
		_log_stack.overflow = nil
	}
	_log_stack.current_node = scope.parent

	sync.mutex_lock(&_log_mutex)
	if _log_initialized && scope.node < len(_log_nodes) {
		_log_record_duration(&_log_nodes[scope.node], elapsed)
	}
	sync.mutex_unlock(&_log_mutex)
}

@(private) _log_find_child :: proc(parent: int, name: string) -> int {
	if parent < 0 || parent >= len(_log_nodes) do return -1
	key := Log_Key{parent=parent, name=raw_data(name)}
	if node, exists := _log_by_key[key]; exists do return node
	return -1
}

@(private) _log_report_node :: proc (sb: ^strings.Builder, index, depth: int) {
	node := _log_nodes[index]
	avg := node.total / time.Duration(node.runs)
	stddev := _log_stddev(node)
	strings.write_byte(sb, '\n')
	for _ in 0..<depth do strings.write_string(sb, "  ")
	fmt.sbprintf(sb, "%s avg=%v min=%v max=%v stddev=%v total=%v runs=%d", node.name, avg, node.min, node.max, stddev, node.total, node.runs)
	child := node.first_child
	for child != 0 {
		_log_report_node(sb, child, depth+1)
		child = _log_nodes[child].next_sibling
	}
}

@(private) _log_report :: proc () {
	child := _log_nodes[0].first_child
	if child == 0 || context.logger.procedure == nil || context.logger.lowest_level > .Info do return

	sb := strings.builder_make()
	defer strings.builder_destroy(&sb)
	strings.write_string(&sb, "Trace summary (inclusive timings):")
	for child != 0 {
		_log_report_node(&sb, child, 0)
		child = _log_nodes[child].next_sibling
	}
	log.info(strings.to_string(sb))
}
