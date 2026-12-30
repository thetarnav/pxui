package main

import "core:fmt"
import "core:time"
import px "../.."

Siblings :: #config(PXUI_BENCH_SIBLINGS, 1200)
// The churn case can hold two generations of siblings plus the root in one frame.
#assert(Siblings > 0 && Siblings <= 4999)
Warmup :: 12
Frames :: 120
Trials :: 5
State :: distinct int
Pattern :: enum {Ordered, Reversed, Churn}

main :: proc () {
	fmt.printf("siblings=%d frames=%d warmup=%d trials=%d\n", Siblings, Frames, Warmup, Trials)
	for pattern in Pattern {
		build, total: [Trials]time.Duration
		for trial in 0..<Trials {
			px.init()
			defer px.shutdown()
			for frame in 0..<Warmup+Frames {
				begin := time.tick_now()
				px.frame_begin()
				start := time.tick_now()
				for i in 0..<Siblings {
					id := i
					if pattern == .Reversed && frame%2 == 1 do id = Siblings-1-i
					if pattern == .Churn && frame%3 == 2 do id += Siblings
					state := px.element_push(State, id)
					fresh := frame == 0 || (pattern == .Churn && frame%3 != 1)
					assert(state^ == (0 if fresh else State(id+1)))
					state^ = State(id+1)
					px.element_pop()
				}
				end := time.tick_now()
				px.frame_end()
				finish := time.tick_now()
				free_all(context.temp_allocator)
				if frame >= Warmup {
					build[trial] += time.tick_diff(start, end)
					total[trial] += time.tick_diff(begin, finish)
				}
			}
		}
		fmt.printf("%v: build %.1f us/frame; total %.1f us/frame\n", pattern, median_us(build), median_us(total))
	}
}

median_us :: proc (samples: [Trials]time.Duration) -> f64 {
	values := samples
	for i in 1..<Trials {
		for j := i; j > 0 && values[j] < values[j-1]; j -= 1 {
			values[j-1], values[j] = values[j], values[j-1]
		}
	}
	return time.duration_microseconds(values[Trials/2])/Frames
}
