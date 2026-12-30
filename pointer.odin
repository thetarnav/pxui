package pxui

// Positions and deltas are in PxUI layout coordinates.
// The host supplies the modifier state at button-down;
// changing it does not transfer a capture.

Pointer_Modifier  :: enum {Shift, Control, Alt, Super, Pan}
Pointer_Modifiers :: bit_set[Pointer_Modifier]

Pointer_Event :: union {
	Pointer_Down,
	Pointer_Move,
	Pointer_Up,
	Pointer_Wheel,
	Pointer_Cancel,
}

Pointer_Down   :: struct {pos: Vec2i, button: Mouse_Button, modifiers: Pointer_Modifiers}
Pointer_Up     :: struct {pos: Vec2i, button: Mouse_Button}
Pointer_Move   :: struct {pos: Vec2i, delta: Vec2f}
Pointer_Wheel  :: struct {pos: Vec2i, delta: Vec2f} // Wheel delta in UI pixels.
Pointer_Cancel :: struct {}

Pointer_Delivery :: struct {
	target:  Element_Handle,
	button:  Mouse_Button, // Not applicable to Pointer_Wheel.
	event:   Pointer_Event,
	clicked: bool, // release over the original, unmodified hit target
}

@(private)
Pointer_State :: struct {
	queued:           [dynamic]Pointer_Event,
	delivered:        [dynamic]Pointer_Delivery,
	capture:          [Mouse_Button]Element_Handle,
	click_candidates: bit_set[Mouse_Button],
	down:             bit_set[Mouse_Button],
	pos:              Vec2i,
	ordered:          bool,
}

// Queue normalized events between frames.
// The first call selects ordered input for this context;
// 	don't also supply button snapshots.
// Time is still supplied through Frame_Input before frame_begin.
pointer_push :: proc (event: Pointer_Event) {
	if !ctx.pointer.ordered {
		ctx.pointer.ordered = true
		ctx.pointer.pos     = ctx.mouse_pos
	}
	append(&ctx.pointer.queued, event)
}

// An ancestor may take a modified press over its descendants.
// The nearest matching ancestor wins.
// This never intercepts a hit on an overlapping sibling.
pointer_capture_descendants :: proc (modifier: Pointer_Modifier, h: Element_Handle = {}, loc := #caller_location) {
	element_get_or_curr(h, loc).capture_modifiers += {modifier}
}

// Capture a button press anywhere in this element's hit subtree.
// A closer declaration wins; a matching modifier override takes precedence.
pointer_capture_button :: proc (btn: Mouse_Button = .Left, h: Element_Handle = {}, loc := #caller_location) {
	element_get_or_curr(h, loc).capture_buttons += {btn}
}

// The current owner of the button, or an empty handle when uncaptured.
pointer_capture_owner :: proc (btn: Mouse_Button = .Left) -> Element_Handle {
	return ctx.pointer.capture[btn]
}

// Ordered deliveries for the current frame.
// The slice is valid while building the frame, until frame_end.
// Use these instead of boolean helpers if multiple
// 	presses of the same button on the same element must be distinguished.
pointer_events :: proc () -> []Pointer_Delivery {
	return ctx.pointer.delivered[:]
}

@(private)
_pointer_frame_begin :: proc () {

	p := &ctx.pointer
	clear(&p.delivered)

	for target in p.capture {
		if target != {} && !_pointer_target_is_interactable(target) do _pointer_cancel_target(target)
	}

	if p.ordered {

		for event in p.queued {
			_pointer_route(event)
		}
		clear(&p.queued)

		ctx.mouse_pos     = p.pos
		ctx.mouse_down    = p.down
		ctx.mouse_changed = {}

		for delivery in p.delivered {
			#partial switch e in delivery.event {
			case Pointer_Down, Pointer_Up: ctx.mouse_changed += {delivery.button}
			}
		}
	}
	else {
		// Snapshot hosts still get capture, but at most one edge per button/frame.
		pos := ctx.mouse_pos
		if pos != p.pos {
			_pointer_route(Pointer_Move{pos, Vec2f(pos - p.pos)})
		}
		if ctx.mouse_wheel != {} do _pointer_route(Pointer_Wheel{pos, ctx.mouse_wheel})
		for btn in Mouse_Button {
			if btn     in ctx.mouse_down && btn not_in p.down do _pointer_route(Pointer_Down{pos, btn, {}})
			if btn not_in ctx.mouse_down && btn     in p.down do _pointer_route(Pointer_Up{pos, btn})
		}
	}
}

@(private)
_pointer_target_is_interactable :: proc (target: Element_Handle) -> bool {
	for h := target; el in element_get(h) {
		if .Non_Interactable in el.flags do return false
		if h == ctx.element_root do return true
		h = el.parent
	}
	return false
}

@(private)
_pointer_hit_root :: proc (pos: Vec2i) -> Element_Handle {
	root := element_root()
	if root.pos_screen == nil || !rect_contains(element_screen_rect(root), pos) do return {}
	return _pointer_hit(pos, root)
}

@(private)
_pointer_hit :: proc (pos: Vec2i, parent: ^Element) -> Element_Handle {
	for h := parent.child_last; h != {}; /**/ {
		el := element_get_assert(h)
		if .Non_Interactable not_in el.flags && rect_contains(element_screen_rect(h), pos) {
			return _pointer_hit(pos, el)
		}
		h = el.prev
	}
	return parent.handle
}

@(private)
_pointer_route :: proc (event: Pointer_Event) {
	p := &ctx.pointer
	switch e in event {
	case Pointer_Down:
		p.pos = e.pos
		if e.button in p.down do return
		p.down += {e.button}
		hit := _pointer_hit_root(e.pos)
		target := hit
		fallback: Element_Handle
		ancestor := hit
		// Explicit tool modifiers take priority over a widget's default capture.
		for el in element_get(ancestor) {
			if el.capture_modifiers & e.modifiers != {} {
				target = el.handle
				break
			}
			if fallback == {} && e.button in el.capture_buttons do fallback = el.handle
			ancestor = el.parent
		}
		if ancestor == {} && fallback != {} do target = fallback
		p.capture[e.button] = target
		if target == hit && target != {} do p.click_candidates += {e.button}
		if target == {} do return
		append(&p.delivered, Pointer_Delivery{target, e.button, event, false})
	case Pointer_Move:
		p.pos = e.pos
		for target, btn in p.capture {
			if target != {} do append(&p.delivered, Pointer_Delivery{target, btn, event, false})
		}
	case Pointer_Up:
		p.pos = e.pos
		if e.button not_in p.down do return
		p.down -= {e.button}
		target := p.capture[e.button]
		p.capture[e.button] = {}
		if target == {} do return
		clicked := e.button in p.click_candidates && _pointer_hit_root(e.pos) == target
		p.click_candidates -= {e.button}
		append(&p.delivered, Pointer_Delivery{target, e.button, event, clicked})
	case Pointer_Wheel:
		p.pos = e.pos
		if e.delta == {} do return
		for h := _pointer_hit_root(e.pos); el in element_get(h) {
			if .Capture_Wheel in el.flags {
				append(&p.delivered, Pointer_Delivery{target=h, event=event})
				break
			}
			h = el.parent
		}
	case Pointer_Cancel:
		for target in p.capture do if target != {} {
			_pointer_cancel_target(target)
		}
		p.down = {}
	}
}

@(private)
_pointer_cancel_target :: proc (target: Element_Handle) {
	p := &ctx.pointer
	for captured, btn in p.capture {
		if captured != target do continue
		p.capture[btn] = {}
		p.click_candidates -= {btn}
		append(&p.delivered, Pointer_Delivery{target, btn, Pointer_Cancel{}, false})
	}
}

@(private)
_pointer_handle :: proc (h: Element_Handle) -> Element_Handle {
	return ctx.element_curr if h == {} else h
}

pointer_is_held :: proc (btn: Mouse_Button = .Left, h: Element_Handle = {}) -> bool {
	owner := pointer_capture_owner(btn)
	return owner != {} && owner == _pointer_handle(h)
}

pointer_is_pressed :: proc (btn: Mouse_Button = .Left, h: Element_Handle = {}) -> bool {
	return _pointer_find(Pointer_Down, btn, h).target != {}
}

pointer_is_released :: proc (btn: Mouse_Button = .Left, h: Element_Handle = {}) -> bool {
	return _pointer_find(Pointer_Up, btn, h).target != {}
}

pointer_is_cancelled :: proc (btn: Mouse_Button = .Left, h: Element_Handle = {}) -> bool {
	return _pointer_find(Pointer_Cancel, btn, h).target != {}
}

pointer_is_clicked :: proc (btn: Mouse_Button = .Left, h: Element_Handle = {}) -> bool {
	target := _pointer_handle(h)
	for delivery in ctx.pointer.delivered {
		if delivery.target == target && delivery.button == btn && delivery.clicked do return true
	}
	return false
}

pointer_press_pos :: proc (btn: Mouse_Button = .Left, h: Element_Handle = {}) -> Vec2i {
	return (_pointer_find(Pointer_Down, btn, h).event.(Pointer_Down) or_else {}).pos
}

pointer_release_pos :: proc (btn: Mouse_Button = .Left, h: Element_Handle = {}) -> Vec2i {
	return (_pointer_find(Pointer_Up, btn, h).event.(Pointer_Up) or_else {}).pos
}

pointer_delta :: proc (btn: Mouse_Button = .Left, h: Element_Handle = {}) -> (delta: Vec2f) {
	target := _pointer_handle(h)
	for delivery in ctx.pointer.delivered {
		if delivery.target == target && delivery.button == btn {
			if e, ok := delivery.event.(Pointer_Move); ok do delta += e.delta
		}
	}
	return
}

@(private)
_pointer_find :: proc ($T: typeid, btn: Mouse_Button, h: Element_Handle) -> Pointer_Delivery {
	target := _pointer_handle(h)
	for i := len(ctx.pointer.delivered)-1; i >= 0; i -= 1 {
		delivery := ctx.pointer.delivered[i]
		if delivery.target != target || delivery.button != btn do continue
		if _, ok := delivery.event.(T); ok do return delivery
	}
	return {}
}

@(private)
_pointer_activation_in :: proc (btn: Mouse_Button, h: Element_Handle, inside, on_press: bool) -> bool {
	for delivery in ctx.pointer.delivered {
		if delivery.button != btn do continue
		if on_press {
			if _, ok := delivery.event.(Pointer_Down); !ok do continue
		} else if !delivery.clicked {
			continue
		}
		is_inside := false
		owner := delivery.target
		for el in element_get(owner) {
			if owner == h {
				is_inside = true
				break
			}
			owner = el.parent
		}
		if inside == is_inside do return true
	}
	return false
}
