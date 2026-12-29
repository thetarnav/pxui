package example

import px ".."
@require import trace "../trace"

@(disabled=!px.ENABLE_TRACE)
trace_init :: proc () {
	when px.ENABLE_TRACE {
		trace.init()
		px.set_trace_hook({begin = trace.begin, end = trace.end})
	}
}

@(disabled=!px.ENABLE_TRACE)
trace_fini :: proc () {
	when px.ENABLE_TRACE {
		px.set_trace_hook({})
		trace.fini()
	}
}
