package main

import "core:flags"
import "core:fmt"
import "core:log"
import "core:os"
import px ".."
import trace "../trace"

Scenario_Kind   :: enum {frame, siblings}
Scenario        :: union {Frame_Config, Siblings_Config}
Churn_Selection :: enum {both, stable, churn}

Options :: struct {
	overflow:          [dynamic]Scenario_Kind `usage:"Scenarios to run: frame, siblings (default: both)"`,
	frames:            int                    `usage:"Measured frames per trial (1..1000000)"`,
	warmup:            int                    `usage:"Unmeasured frames per trial (0..1000000)"`,
	trials:            int                    `usage:"Independent trials (1..1000000)"`,
	groups:            int                    `usage:"Frame scenario: groups of 32 leaves (0 sweeps 4, 50, 240)"`,
	churn:             Churn_Selection        `usage:"Frame scenario: stable, churn, or both"`,
	transition_stride: int                    `usage:"Frame scenario: declare a width transition every N leaves (0 disables them)"`,
	siblings:          int                    `usage:"Sibling scenario: number of root siblings (1..4999)"`,
	pattern:           Sibling_Pattern        `usage:"Sibling scenario: ordered, reversed, churn, tail, middle, or all"`,
}

bench_defaults :: proc () -> Options {
	return {frames=120, warmup=20, trials=5, siblings=1200}
}

invalid_option :: proc (opts: Options) -> string {
	if opts.frames < 1 || opts.frames > 1_000_000 do return "--frames must be in 1..1000000"
	if opts.warmup < 0 || opts.warmup > 1_000_000 do return "--warmup must be in 0..1000000"
	if opts.trials < 1 || opts.trials > 1_000_000 do return "--trials must be in 1..1000000"
	if opts.groups < 0 || opts.groups > Max_Groups do return "--groups must be in 0..243"
	if opts.transition_stride < 0 do return "--transition-stride must be nonnegative"
	if opts.siblings < 1 || opts.siblings > Max_Siblings do return "--siblings must be in 1..4999"
	return ""
}

#assert(px.ENABLE_TRACE, "Build benchmarks with -define:PXUI_ENABLE_TRACE=true")

main :: proc () {
	opts := bench_defaults()
	defer delete(opts.overflow)
	flags.parse_or_exit(&opts, os.args, .Unix)
	if invalid := invalid_option(opts); invalid != "" {
		fmt.eprintln(invalid)
		os.exit(2)
	}

	context.logger = log.create_console_logger(.Info, opt={})

	fmt.printf("Trace-enabled: %d measured frames, %d warm-up frames, %d trials per case\n", opts.frames, opts.warmup, opts.trials)

	scenarios := opts.overflow[:]
	if len(scenarios) == 0 do scenarios = {.frame, .siblings}

	for scenario in scenarios {
		switch scenario {
		case .frame:    run_frame_scenarios(opts)
		case .siblings: run_sibling_scenarios(opts)
		}
	}
}

run_case :: proc (opts: Options, scenario: Scenario) {
	trace.init()
	defer trace.fini()
	for _ in 0..<opts.trials {
		px.init()
		for frame in 0..<opts.warmup do run_benchmark_frame(scenario, frame)
		px.set_trace_hook({begin=trace.begin, end=trace.end})
		for frame in opts.warmup..<opts.warmup+opts.frames do run_benchmark_frame(scenario, frame)
		px.set_trace_hook({})
		px.shutdown()
	}
}

run_benchmark_frame :: proc (scenario: Scenario, frame: int) {
	px.frame_set_input({mouse_pos={-1, -1}, time=frame*16})
	defer free_all(context.temp_allocator)
	commands: []px.Draw_Command
	{
		px.trace("Frame")
		px.frame_begin()
		{
			px.trace("Build")
			switch config in scenario {
			case Frame_Config: build_grouped_frame(config, frame)
			case Siblings_Config: build_siblings(config, frame)
			}
		}
		px.frame_end()
		if _, ok := scenario.(Frame_Config); ok do commands = px.get_draw_commands(context.temp_allocator)
	}
	if config, ok := scenario.(Frame_Config); ok do assert(len(commands) == config.groups*Leaves)
}
