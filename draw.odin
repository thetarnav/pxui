package pxui

import "core:slice"
import la "core:math/linalg"

// Draw request relative to emiting element.
// Stored internally until layout is solved.
// Can be emitted from frame immediately
//  or from layout/effect callbacks.
Draw_Request :: struct {
	using place: Placement,
	next:        Draw_Request_Handle,
	var:         Draw_Variant,
}
// Index to ctx.draw_reqs
Draw_Request_Handle :: distinct int

// Draw command with screen position.
// Output for the user renderer.
Draw_Command :: struct {
	dst: Rect, // screen
	var: Draw_Variant,
}

Draw_Variant :: union {
	Draw_Texture,
	Draw_Color,
	Draw_Scissor,
	Draw_Layer,
}

Draw_Color   :: Color
Texture_Token :: distinct u64 // user-owned handle; zero is unset
Draw_Texture :: struct {
	token: Texture_Token,
	src:   Rect, // source region in texels
	fit:   Texture_Fit,
	tint:  Color,
}
Texture_Fit :: enum {
	Contain, // uniformly scale and center inside the destination
	Cover,   // fill the destination with a centered crop of the source
	Stretch, // fill the destination without preserving aspect ratio
	Repeat,  // keep original pixel size and aspect ratio, repeat and crop at the right/bottom
	Fixed,   // keep original pixel size, anchored at top-left and clipped when needed
}
Draw_Scissor :: struct {reset: bool}
Draw_Layer   :: struct {opacity: f32, bounds: Rect}

draw :: proc (req: Draw_Request, h: Element_Handle = {}) {
	el := element_get_or_curr(h)
	append(&ctx.draw_reqs, req)
	req_id := Draw_Request_Handle(len(ctx.draw_reqs)) // 0 is nil req
	// Link new draw request
	if prev, has_prev := draw_get(el.draw_last); has_prev {
		prev.next = req_id
	} else {
		el.draw_first = req_id
	}
	el.draw_last = req_id
}
// Gets draw request from current frame's buffer
draw_get :: proc (h: Draw_Request_Handle) -> (req: ^Draw_Request, ok: bool) #no_bounds_check {
	idx := int(h)-1
	if idx < 0 || idx >= len(ctx.draw_reqs) do return
	return &ctx.draw_reqs[idx], true
}
// Gets draw request from previous frame's buffer
draw_get_last_frame :: proc (h: Draw_Request_Handle) -> (req: ^Draw_Request, ok: bool) #no_bounds_check {
	idx := int(h)-1
	if idx < 0 || idx >= len(ctx.draw_reqs_prev) do return
	return &ctx.draw_reqs_prev[idx], true
}

draw_color   :: proc (place: Placement, color: Color,      h: Element_Handle = {}) {draw({place=place, var=color},          h)}
draw_tex     :: proc (place: Placement, tex: Draw_Texture, h: Element_Handle = {}) {draw({place=place, var=tex},            h)}
draw_scissor :: proc (place: Placement,                    h: Element_Handle = {}) {draw({place=place, var=Draw_Scissor{}}, h)}

@(private)
_draw_tiled :: proc (cmds: ^[dynamic]Draw_Command, tex: Draw_Texture, dst: Rect) {
	f, d := tex.src.size, dst.size
	if tex.token == 0 || f.x <= 0 || f.y <= 0 || d.x <= 0 || d.y <= 0 do return
	for y := 0; y < d.y; y += f.y {
	for x := 0; x < d.x; x += f.x {
		clip := la.min(f, d - {x, y})
		tile := tex
		tile.src.size = clip
		tile.fit = .Fixed
		append(cmds, Draw_Command{{dst.pos + {x, y}, clip}, tile})
	}}
}

// Returns centered destination/source rectangles for scaled modes.
// Fixed crops from the source's top-left;
// Repeat is expanded by get_draw_commands.
texture_fit_rects :: proc (dst, src: Rectf, fit: Texture_Fit) -> (draw_dst, draw_src: Rectf, ok: bool) {
	if dst.size.x <= 0 || dst.size.y <= 0 || src.size.x <= 0 || src.size.y <= 0 do return
	draw_dst, draw_src = dst, src
	switch fit {
	case .Stretch:
	case .Fixed:
		size := la.min(dst.size, src.size)
		draw_dst.size, draw_src.size = size, size
	case .Contain, .Cover:
		scale_x, scale_y := dst.size.x / src.size.x, dst.size.y / src.size.y
		scale := min(scale_x, scale_y) if fit == .Contain else max(scale_x, scale_y)
		if fit == .Contain {
			draw_dst.size = src.size * scale
			draw_dst.pos = dst.pos + (dst.size-draw_dst.size)*0.5
		} else {
			draw_src.size = dst.size / scale
			draw_src.pos = src.pos + (src.size-draw_src.size)*0.5
		}
	case .Repeat:
		return
	}
	return draw_dst, draw_src, true
}

get_draw_commands :: proc (allocator := context.allocator) -> []Draw_Command {

	trace(#procedure)

	cmds := make([dynamic]Draw_Command, 0, len(ctx.draw_reqs) * 2, allocator)
	defer shrink(&cmds)

	Scrissor :: struct {rect: Rect, el: ^Element}
	scissors := make([dynamic]Scrissor, context.temp_allocator)

	Layer_Bounds :: struct {command_index: int, rect: Rect, has_rect: bool}
	layer_bounds := make([dynamic]Layer_Bounds, context.temp_allocator)

	Data :: struct #all_or_none {cmds: ^[dynamic]Draw_Command, scissors: ^[dynamic]Scrissor, layers: ^[dynamic]Layer_Bounds}
	context.user_ptr = &(Data{&cmds, &scissors, &layer_bounds})

	record_visible :: proc (dst: Rect) {
		using data := (^Data)(context.user_ptr)^
		if len(data.layers) == 0 do return
		visible := dst
		if len(scissors) > 0 {
			visible = rect_intersetcion(visible, slice.last(scissors[:]).rect)
		}
		if visible.size.x <= 0 || visible.size.y <= 0 do return
		layer := &data.layers[len(data.layers)-1]
		layer.rect = rect_union(layer.rect, visible) if layer.has_rect else visible
		layer.has_rect = true
	}

	root := element_root()
	visit_siblings(root.child_first)

	visit_siblings :: proc (h: Element_Handle) {
		using data := (^Data)(context.user_ptr)^
		h := h
		for el in element_get(h) {
			defer h = el.next
			visit_element_before(el)
			// A nonempty clip may still admit overflowing descendants. Only an
			// empty effective clip proves the children cannot draw anything.
			if len(scissors) == 0 || rect_has_area(slice.last(scissors[:]).rect) {
				visit_siblings(el.child_first)
			}
			visit_element_after(el)
		}
	}

	rect_has_area :: proc (rect: Rect) -> bool {
		return rect.size.x > 0 && rect.size.y > 0
	}

	visit_element_before :: proc (el: ^Element) {
		using data := (^Data)(context.user_ptr)^

		box_size := element_box_size(el)

		if el.derived_transparency > 0 {
			dst := element_screen_rect(el)
			append(cmds, Draw_Command{dst, Draw_Layer{opacity = 1-el.derived_transparency}})
			append(data.layers, Layer_Bounds{command_index=len(cmds)-1})
		}

		req_id := el.draw_first
		for req in draw_get(req_id) {
			defer req_id = req.next

			src := (req.var.(Draw_Texture) or_else {}).src

			dst: Rect
			dst.size = _placement_ref_to_box_size(req, _placement_calc_ref_size(req, box_size, src.size))
			dst.pos  = el.pos_screen.? +
			           _placement_calc_rel_pos(req, box_size, dst.size)

			switch v in req.var {
			case Draw_Texture:
				if v.token == 0 || v.src.size.x <= 0 || v.src.size.y <= 0 || dst.size.x <= 0 || dst.size.y <= 0 do continue
				if len(scissors) > 0 {
					visible := rect_intersetcion(dst, slice.last(scissors[:]).rect)
					if visible.size.x <= 0 || visible.size.y <= 0 do continue
				}
				if v.fit == .Repeat {
					_draw_tiled(cmds, v, dst)
					record_visible(dst)
				} else if v.fit == .Fixed {
					fixed := v
					dst.size = la.min(dst.size, v.src.size)
					fixed.src.size = dst.size
					append(cmds, Draw_Command{dst, fixed})
					record_visible(dst)
				} else {
					append(cmds, Draw_Command{dst, v})
					record_visible(dst)
				}

			case Draw_Color:
				if len(scissors) > 0 {
					visible := rect_intersetcion(dst, slice.last(scissors[:]).rect)
					if visible.size.x <= 0 || visible.size.y <= 0 do continue
				}
				append(cmds, Draw_Command{dst, v})
				record_visible(dst)

			case Draw_Scissor:
				rect := rect_intersetcion(dst, slice.last(scissors[:]).rect) if len(scissors) > 0 else dst
				append(scissors, Scrissor{rect, el})
				append(cmds, Draw_Command{rect, v})
				if !rect_has_area(rect) do return

			case Draw_Layer:
				// emitted before draw requests
			}
		}
	}

	visit_element_after :: proc (el: ^Element) {
		using data := (^Data)(context.user_ptr)^

		// End scissor
		if len(scissors) > 0 && slice.last(scissors[:]).el == el {
			for len(scissors) > 0 && slice.last(scissors[:]).el == el do pop_safe(scissors)
			if len(scissors) > 0 {
				append(cmds, Draw_Command{slice.last(scissors[:]).rect, Draw_Scissor{false}})
			} else {
				append(cmds, Draw_Command{{}, Draw_Scissor{true}})
			}
		}

		// Close layer
		if el.derived_transparency > 0 {
			layer := pop(data.layers)
			if !layer.has_rect {
				// No draw survived the group's clips. Its balanced scissor
				// commands and layer opener can all be discarded together.
				resize(cmds, layer.command_index)
				return
			}
			bounds := layer.rect
			cmds[layer.command_index].dst = bounds
			cmds[layer.command_index].var = Draw_Layer{opacity=1-el.derived_transparency, bounds=bounds}
			append(cmds, Draw_Command{bounds, Draw_Layer{opacity=1, bounds=bounds}})
			record_visible(bounds)
		}
	}

	return cmds[:]
}
