package main

import "core:fmt"
import px ".."

Sibling_Pattern :: enum {all, ordered, reversed, churn, tail, middle}
Siblings_Config :: struct {
	count: int,
	pattern: Sibling_Pattern,
}

Sibling_State :: distinct int
// The churn case can hold two generations of siblings plus the root in one frame.
Max_Siblings :: 4999

run_sibling_scenarios :: proc (opts: Options) {
	for pattern in ([?]Sibling_Pattern{.ordered, .reversed, .churn, .tail, .middle}) {
		if opts.pattern != .all && opts.pattern != pattern do continue
		fmt.printf("\nsiblings: %d root siblings, pattern=%v\n", opts.siblings, pattern)
		run_case(opts, Siblings_Config{opts.siblings, pattern})
	}
}

build_siblings :: proc (config: Siblings_Config, frame: int) {
	for i in 0..<config.count {
		changed := config.count-1 if config.pattern == .tail else config.count/2
		edited := config.pattern == .tail || config.pattern == .middle
		if edited && i == changed && frame%2 == 1 do continue
		id := i
		if config.pattern == .reversed && frame%2 == 1 do id = config.count-1-i
		if config.pattern == .churn && frame%3 == 2 do id += config.count
		state := px.element_push(Sibling_State, id)
		fresh := frame == 0 || (config.pattern == .churn && frame%3 != 1) || (edited && i == changed)
		assert(state^ == (0 if fresh else Sibling_State(id+1)))
		state^ = Sibling_State(id+1)
		px.element_pop()
	}
}
