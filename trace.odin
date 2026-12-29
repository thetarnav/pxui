package pxui

ENABLE_TRACE :: #config(PXUI_ENABLE_TRACE, false)

Trace_Hook :: struct {
	begin: proc (name: string, loc: Source_Code_Location),
	end:   proc (),
}

when ENABLE_TRACE {
	@(private) _trace_hook: Trace_Hook
}

// Set or clear the process-wide hook only when no traced work is running.
// Callbacks run on the calling thread, with scopes paired in LIFO order.
@(disabled=!ENABLE_TRACE)
set_trace_hook :: proc (hook: Trace_Hook) {
	when ENABLE_TRACE {
		assert((hook.begin == nil) == (hook.end == nil))
		_trace_hook = hook
	}
}

// Begin a scope with a static label. Pair it with trace_end on the same thread.
@(disabled=!ENABLE_TRACE)
trace_begin :: proc (name: string, loc := #caller_location) {
	when ENABLE_TRACE {
		if _trace_hook.begin != nil do _trace_hook.begin(name, loc)
	}
}

@(disabled=!ENABLE_TRACE)
trace_end :: proc () {
	when ENABLE_TRACE {
		if _trace_hook.end != nil do _trace_hook.end()
	}
}

// Trace the enclosing lexical scope, including early returns.
when ENABLE_TRACE {
	@(deferred_none=trace_end)
	trace :: proc ($name: string, loc := #caller_location) {
		trace_begin(name, loc)
	}
} else {
	@(disabled=true)
	trace :: proc (name: string, loc := #caller_location) {}
}
