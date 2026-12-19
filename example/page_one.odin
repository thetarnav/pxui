package example

import "core:container/handle_map"
import px ".."

page_one :: proc (
	ws: Vec2i,
) {
	px.v_stack()
	px.width_fill()

	{
		px.h_stack()
		px.margin(4)

		{
			px.panel()
			px.nine_slice(PANEL_TEXTURE_TOKEN, **px.atlas_textures[.Border_Rounded])

			px.margin_right(4)

			px.h_stack()
			px.padding(3)

			{
				counter()
				px.padding(3, 1)
				px.margin_right(1)
			}

			{
				counter()
				px.padding(4, 2)
			}
		}

		{
			px.panel()
			px.nine_slice(PANEL_TEXTURE_TOKEN, **px.atlas_textures[.Border_Rounded])

			count := counter()
			px.padding(6, 4)
			count^ += 1
		}
	}

	{
		px.rect_cut(.H, gap=3)
		px.width(1.0)
		px.background_color(COLOR_LIGHT_BROWN)
		px.padding(4)
		px.margin(4)
		px.opacity(0.5)

		{
			counter()
			px.padding(2)
		}

		{
			px.panel()
			px.background_color(COLOR_LIGHT_YELLOW)
			px.size_fill()

			// Subtrees are evaluated after upper layout is solved
			px.subtree(proc () {
				size := px.element_box_size()

				px.panel()
				px.center()
				px.textf("%ix%i %s", **size, px.is_init() ? "I" : "A", color=COLOR_BROWN)
			})
		}

		{
			px.panel()
			px.background_color(COLOR_LIGHT_PURPLE)
			px.height_fill()
			px.padding_h(4)

			px.panel()
			px.center()
			px.textf("%i", handle_map.len(px.ctx.elements), color=COLOR_BROWN)
		}

		{
			px.panel()
			px.background_color(COLOR_LIGHT_BLUE)
			px.size_fill()
		}
	}

	{px.flex_h(gap={2, 4})
		px.width_fill()
		px.max_width(400)
		px.background_color(COLOR_DARK_GRAY)
		px.padding(4)
		px.margin(4)

		for i in 0..<10 {
			px.panel()
			px.background_color(COLOR_LIGHT_RED)
			px.width((i % 5) * 10 + 16)
			px.height(14)
		}
	}

	{px.flex_h(gap={2, 4})
		px.max_width_fill()
		px.background_color(COLOR_DARK_GRAY)
		px.padding(4)
		px.margin(4)

		{px.panel()
			px.size_hv(60, 30)
			px.background_color(COLOR_LIGHT_YELLOW)
			px.opacity(0.8)
		}
		{px.panel()
			px.size_hv(100, 20)
			px.background_color(COLOR_LIGHT_RED)
			px.opacity(0.8)
		}
		{px.panel()
			px.size_hv(80, 40)
			px.background_color(COLOR_DARK_RED)
			px.opacity(0.8)
		}
	}

	{px.scroll_area()
		px.width_fill()
		px.height(120)
		px.margin(4)
		px.margin_right(16)
		px.background_color(COLOR_LIGHT_BROWN)

		defer {
			px.scrollbar(10, 14)
			px.background_color({180, 140, 100, 200})

			px.scrollbar_thumb()
			grabbed := px.scrollbar_is_dragging()

			px.panel()
			px.size_fill()
			px.margin(2)
			if px.is_hovered() || grabbed {
				px.background_color({250, 220, 180, 255})
			} else {
				px.background_color({230, 200, 160, 255})
			}
		}

		px.panel()
		px.width_fill()

		cols := 4
		if      ws.x < 250 do cols = 3
		else if ws.x > 400 do cols = 5
		px.masonry(cols, gap={4, 6})
		px.width_fill()
		px.padding(4)

		{
			px.v_stack()
			px.width_fill()
			px.background_color({100, 100, 100, 255})

			for _ in 0..<2 {
				px.panel()
				px.width_fill()
				px.height(30)
				px.margin(2)
				px.background_color(COLOR_LIGHT_YELLOW)
			}
		}

		for i in 0..<8 {
			px.rect_cut()
			px.width_fill()
			px.padding(1)
			px.background_color(COLOR_LIGHT_YELLOW)

			for j in 0..<2 {
				px.panel()
				px.background_color(COLOR_LIGHT_RED)
				px.width_fill()
				px.height((i % 5) * 10 + 16 + j * 16)
				px.margin(1)
			}
		}
	}

	if px.memo(1) {
		px.panel()
		px.padding(12, 8)
		px.width_fill()

		px.paragraph(`PXUI is a pixel-art focused and aseprite-inspired Odin UI library.
Currently offering an immediate-mode API, layout, text and texture primitives
as well as React-like layout/effect "hooks"—used to implement all builtin components.
Can be used with any rendering backend—see example/ for use with karl2d.`, COLOR_BROWN)
	}

	{
		px.panel()
		px.margin(2)
		px.padding(8, 2)
		px.background_color(COLOR_BROWN)
		px.text("END OF PAGE")
	}

	// ─── Input components demo ──────────────────────────────────────
	// These controls drive layout data in the demo above.
	{
		px.panel()
		px.margin(2)
		px.padding(8, 4)
		px.width_fill()
		px.background_color({50, 50, 60, 255})

		px.v_stack()
		px.width_fill()

		// Checkbox: toggles the centered cross in the top panel.
		{
			px.checkbox(&show_cross)

			px.h_stack()

			{
				px.panel()
				px.size_px({12, 12})
				px.margin_right(4)
				px.background_color(COLOR_WHITE if show_cross else COLOR_DARK_GRAY)
			}

			px.panel()
			px.center_y()

			px.textf("Show cross", color=COLOR_TEXT)
		}

		// Radio: selects the inner panel's background color.
		{
			px.radio_group(&inner_color_idx)

			px.h_stack()

			px.text("BG = ", color=COLOR_TEXT)

			for i in 0..=2 {
				px.radio(i)
				px.padding_right(4)
				name: string
				switch i {
				case 0: name = "white"
				case 1: name = "gray"
				case 2: name = "blue"
				}
				px.text(name, color=COLOR_WHITE if inner_color_idx == i else COLOR_TEXT)
			}
		}

		// Slider: controls the inner panel's padding.
		slider(&cross_size_f, 4, 100)

			// Vertical slider demo: show that the slider works on either axis.
		{
			px.slider(&cross_size_f, min=4, max=60, axis=.V)
			px.width(20)
			px.height(80)
			px.background_color(COLOR_WHITE)

			px.slider_thumb()
			px.width_fill()
			px.height(20)
			px.background_color(COLOR_LIGHT_BLUE)
		}
	}
}
