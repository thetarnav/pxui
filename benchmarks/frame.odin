package main

import "core:fmt"
import px ".."

Frame_Config :: struct {
	groups, transition_stride: int,
	churn: bool,
}

Group :: struct {}
Leaf :: struct { visits: u64, payload: [3]u64 }
Leaves :: 32
// Churn may retain another quarter of the leaves until frame_end.
Max_Groups :: 9998 / (1 + Leaves + Leaves/4)

run_frame_scenarios :: proc (opts: Options) {
	sizes := []int{4, 50, 240}
	single := [1]int{opts.groups}
	if opts.groups != 0 do sizes = single[:]
	for groups in sizes {
		for churn in ([?]bool{false, true}) {
			if opts.churn == .stable && churn || opts.churn == .churn && !churn do continue
			fmt.printf("\nframe: %d groups, %d elements, churn=%v, transition stride=%d\n",
				groups, 1 + groups*(1+Leaves), churn, opts.transition_stride)
			run_case(opts, Frame_Config{groups, opts.transition_stride, churn})
		}
	}
}

build_grouped_frame :: proc (config: Frame_Config, frame: int) {
	px.size_px({Leaves*8, config.groups*8})
	for row in 0..<config.groups {
		px.element_push(Group, row+1)
		px.position_absolute()
		px.top(row*8)
		px.size_px({Leaves*8, 8})
		for col in 0..<Leaves {
			// Alternate group-local identities for 25% of leaves; the others retain state.
			fresh := config.churn && col%4 == 0
			id := col+1 + (frame%2)*Leaves if fresh else col+1
			state := px.element_push(Leaf, id)
			assert(state.visits == (0 if fresh else u64(frame)))
			state.visits += 1
			px.position_absolute()
			px.left(col*8)
			px.size_px({8, 8})
			if config.transition_stride > 0 && col%config.transition_stride == 0 do px.transition(.width)
			px.background_color({u8(col), u8(state.visits % 255), 20, 255})
			px.element_pop()
		}
		px.element_pop()
	}
}
