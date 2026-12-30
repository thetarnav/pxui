package main

import "core:fmt"
import "core:time"
import px "../.."

Group :: struct {}
Leaf :: struct { visits: u64, payload: [3]u64 }
Leaves :: 32
Animation_Stride :: #config(PXUI_BENCH_ANIMATION_STRIDE, 0)
Warmup :: 20
Frames :: 120
Trials :: 5

main :: proc () {
	fmt.printf("Grouped frames: %d leaves/group, %d timed frames, %d warm-up frames, %d trials, transition stride %d\n",
		Leaves, Frames, Warmup, Trials, Animation_Stride)
	fmt.println("Groups  Elements  Churn  Begin us  Build us  End us  Draw us  Total us")
	for groups in ([?]int{4, 50, 240}) {
		for churn in ([?]bool{false, true}) {
			medians: [5][Trials]f64
			for trial in 0..<Trials {
				px.init()
				defer px.shutdown()
				elapsed: [5]time.Duration
				for frame in 0..<Warmup+Frames {
					px.frame_set_input({mouse_pos={-1, -1}, time=frame*16})
					begin := time.tick_now()
					px.frame_begin()
					build := time.tick_now()
					build_tree(groups, frame, churn)
					finish := time.tick_now()
					px.frame_end()
					draw := time.tick_now()
					commands := px.get_draw_commands(context.temp_allocator)
					end := time.tick_now()
					assert(len(commands) == groups*Leaves)
					free_all(context.temp_allocator)
					if frame >= Warmup {
						elapsed += {time.tick_diff(begin, build), time.tick_diff(build, finish),
							time.tick_diff(finish, draw), time.tick_diff(draw, end), time.tick_diff(begin, end)}
					}
				}
				for d, i in elapsed do medians[i][trial] = time.duration_microseconds(d)/Frames
			}
			fmt.printf("%6d  %8d  %5v", groups, 1 + groups*(1+Leaves), churn)
			for samples in medians {
				values := samples
				for i in 1..<len(values) {
					for j := i; j > 0 && values[j] < values[j-1]; j -= 1 {
						values[j-1], values[j] = values[j], values[j-1]
					}
				}
				fmt.printf("  %8.1f", values[Trials/2])
			}
			fmt.println()
		}
	}
}

build_tree :: proc (groups, frame: int, churn: bool) {
	px.size_px({Leaves*8, groups*8})
	for row in 0..<groups {
		px.element_push(Group, row+1)
		px.position_absolute()
		px.top(row*8)
		px.size_px({Leaves*8, 8})
		for col in 0..<Leaves {
			// Alternate group-local identities for 25% of leaves; the others retain state.
			fresh := churn && col%4 == 0
			id := col+1 + (frame%2)*Leaves if fresh else col+1
			state := px.element_push(Leaf, id)
			assert(state.visits == (0 if fresh else u64(frame)))
			state.visits += 1
			px.position_absolute()
			px.left(col*8)
			px.size_px({8, 8})
			when Animation_Stride > 0 {
				if col%Animation_Stride == 0 do px.transition(.width)
			}
			px.background_color({u8(col), u8(state.visits % 255), 20, 255})
			px.element_pop()
		}
		px.element_pop()
	}
}
