/*

Opt-in, headless context menus. Keep a zero-initialized Context_Menu_State
for the lifetime of your UI. One root menu can be open at a time. Call
context_menu_frame_begin after frame_begin, then context_menu on each
trigger while building the scene. Call context_menu_frame_end at the root,
after building the scene and before frame_end. The active menu is built on
top of the scene, once per frame.

A right click on the trigger itself opens the menu at the release position.
Left or right presses outside dismiss it without consuming input. Omitting
the trigger also dismisses it. Builders are submitted every frame, not
retained across frames. The data argument is copied by value; anything it
points to must remain valid until context_menu_frame_end.

Build and style the popup with ordinary PxUI primitives. Use a scoped
context_menu_item for each row and stable IDs for rows that can move or
disappear. Use context_menu_hovered for highlighting (including when a
descendant submenu is hovered). Submenus open beside the parent popup,
flipping left if needed, and popups are kept within the viewport when they
fit. Call context_menu inside an item to add a submenu, or use is_clicked
and context_menu_close for a leaf action. Make decorative children
non-interactable if the row should own their clicks.

*/
package pxui

import "base:runtime"

Context_Menu_State :: struct {
	trigger: Element_Handle,
	anchor:  Vec2i,
	popup:   Element_Handle,
}

@(private)
_Context_Menu_Builder :: struct {
	call:   proc (rawptr),
	data:   rawptr,
	owner:  Element_Handle,
	parent: Element_Handle,
	anchor: _Context_Menu_Anchor,
}

@(private)
_Context_Menu_Anchor :: struct {
	pos:        Vec2i,
	flip_edge:  Maybe(int),
}

@(private)
_Context_Menu_Popup :: struct {
	parent, owner: Element_Handle,
	anchor:        _Context_Menu_Anchor,
}

@(private)
_Context_Menu_Item :: struct {}

@(private)
_context_menu_frame: struct {
	state:    ^Context_Menu_State,
	pending:  _Context_Menu_Builder,
	open_on:  Element_Handle,
	open_pos: Vec2i,
}

context_menu_frame_begin :: proc (state: ^Context_Menu_State) {
	assert(state != nil && _context_menu_frame.state == nil)
	_context_menu_frame.state = state
	// Keep pointer order even when a click and dismissal arrive together.
	for delivery in pointer_events() {
		if delivery.button == .Middle do continue
		#partial switch event in delivery.event {
		case Pointer_Down:
			if (state.trigger != {} || _context_menu_frame.open_on != {}) &&
			   _context_menu_containing_popup(delivery.target) == {} {
				context_menu_close()
			}
		case Pointer_Up:
			if delivery.button == .Right && delivery.clicked {
				_context_menu_frame.open_on  = delivery.target
				_context_menu_frame.open_pos = event.pos
			}
		}
	}
}

context_menu_frame_end :: proc () {
	state := _context_menu_frame.state
	assert(state != nil && element_curr() == element_root())
	defer _context_menu_frame = {}

	if _context_menu_frame.pending.call == nil {
		context_menu_close()
		return
	}

	// Each popup can enqueue at most one hovered child. Build that child as
	// the next root sibling, outside the parent's layout, clipping and hit box.
	last_popup: Element_Handle
	for state.trigger != {} && _context_menu_frame.pending.call != nil {

		builder := _context_menu_frame.pending
		_context_menu_frame.pending = {}

		popup := element_push(_Context_Menu_Popup, transmute(u64)builder.owner)
		popup^ = {builder.parent, builder.owner, builder.anchor}

		last_popup = element_curr()

		position_absolute()
		layout(.X, proc () {_context_menu_place(.X)})
		layout(.Y, proc () {_context_menu_place(.Y)})

		builder.call(builder.data)

		element_pop()
	}

	if state.trigger != {} {
		state.popup = last_popup
	}

	_context_menu_place :: proc (axis: Axis) {
		el := element_curr()
		anchor := element_state(_Context_Menu_Popup, el).anchor
		size := element_box_size(el, axis)
		limit := max(0, element_box_size(element_root(), axis) - size)
		pos := anchor.pos[axis]
		if edge, can_flip := anchor.flip_edge.?; axis == .X && pos > limit && can_flip {
			pos = edge - size
		}
		element_set_pos(el, axis, clamp(pos, 0, limit))
	}
}

// With size=0, data is borrowed until this frame's menu builders finish.
// Otherwise copy size bytes with the given alignment, only if the builder is active.
context_menu_raw :: proc (build: proc (rawptr), data: rawptr, size := 0, alignment := 1) {
	assert(_context_menu_frame.state != nil && build != nil)

	owner := element_curr()
	state := _context_menu_frame.state

	entry: _Context_Menu_Builder
	entry.owner = owner

	if element_matches(_Context_Menu_Item) {
		if !context_menu_hovered() do return
		entry.parent = _context_menu_containing_popup(element_parent(owner))
		popup_rect := element_screen_rect(entry.parent)
		entry.anchor = {
			pos       = {popup_rect.pos.x + popup_rect.size.x, element_screen_pos(owner).y},
			flip_edge = popup_rect.pos.x,
		}
	} else {
		if _context_menu_frame.open_on == owner {
			state.trigger = owner
			state.anchor = _context_menu_frame.open_pos
		}
		if state.trigger != owner do return
		entry.anchor.pos = state.anchor
	}

	entry.call = build
	if size == 0 {
		entry.data = data
	} else {
		copy, err := runtime.mem_alloc(size, alignment, allocator=context.temp_allocator)
		assert(err == nil)
		entry.data = raw_data(copy)
		runtime.mem_copy_non_overlapping(entry.data, data, size)
	}
	_context_menu_frame.pending = entry
}

context_menu_with_data :: proc (build: proc ($T), data: T) {
	assert(build != nil)
	Payload :: struct {build: proc (T), data: T}
	payload := Payload{build, data}
	context_menu_raw(proc (data: rawptr) {
		payload := (^Payload)(data)
		payload.build(payload.data)
	}, rawptr(&payload), size_of(Payload), align_of(Payload))
}
context_menu_no_data :: proc (build: proc ()) {
	assert(build != nil)
	context_menu_raw(proc (data: rawptr) {(proc ())(data)()}, rawptr(build))
}

context_menu :: proc {context_menu_with_data, context_menu_no_data}

context_menu_item_begin :: proc (#any_int id: u64 = 0, loc := #caller_location) {
	element_push(_Context_Menu_Item, id, loc)
}

context_menu_item_end :: proc () {
	assert(element_matches(_Context_Menu_Item))
	element_pop()
}

@(deferred_none=context_menu_item_end)
context_menu_item :: proc (#any_int id: u64 = 0, loc := #caller_location) {
	context_menu_item_begin(id, loc)
}

context_menu_hovered :: proc (h: Element_Handle = {}) -> bool {
	item := element_get_or_curr(h)
	assert(element_matches(_Context_Menu_Item, h=item) && _context_menu_frame.state != nil)
	if is_init(item) do return false
	parent := _context_menu_containing_popup(element_parent(item))
	mouse := mouse_pos()
	branch: Element_Handle
	for popup := _context_menu_frame.state.popup; popup != {}; /**/ {
		if _, ok := element_get(popup); !ok do break
		info := element_state(_Context_Menu_Popup, popup)
		defer popup = info.parent
		if branch == {} && rect_contains(element_screen_rect(popup), mouse) do branch = popup
		if branch == {} do continue
		if popup == parent {
			return branch == popup && rect_contains(element_screen_rect(item), mouse)
		}
		if info.owner == item do return true
	}
	return false
}

context_menu_close :: proc () {
	assert(_context_menu_frame.state != nil)
	_context_menu_frame.state^ = {}
	_context_menu_frame.pending = {}
	_context_menu_frame.open_on = {}
}

context_menu_is_open :: proc (state: ^Context_Menu_State) -> bool {
	return state.trigger != {}
}

@(private)
_context_menu_containing_popup :: proc (h: Element_Handle) -> Element_Handle {
	root := element_root()
	for h := h; h != {} && h != root; h = element_parent(h) {
		_ = element_get(h) or_break
		if element_matches(_Context_Menu_Popup, h=h) {
			return h
		}
	}
	return {}
}
