package pxui

import "base:runtime"

import "core:io"
import "core:strings"
import "core:mem"
import hm "core:container/handle_map"

@private
Source_Code_Location :: runtime.Source_Code_Location

Vec2i  :: [2]int
Vec2f  :: [2]f32
RGBA   :: [4]u8
Color  :: RGBA
Rect   :: struct {using pos: Vec2i, size: Vec2i}
Rectf  :: struct {using pos: Vec2f, size: Vec2f}
Insets :: struct {l, t, r, b: int}

WHITE :: Color{255, 255, 255, 255}

Content :: struct {}
Fill    :: struct {}
Sizing :: union {
	// nil — not set; for size it defaults to Content, for other props it's zero or unused
	Content, // derive from content - default
	Fill,    // fill available space
	int,     // absolute - pixels
	f32,     // relative - percent
}
Sizing_2D :: [2]Sizing

@rodata FILL    := Fill{}
@rodata CONTENT := Content{}

Placement :: struct {
	pos, size, min, max, origin: Sizing_2D,
	margin, padding:             Insets,
	aspect_ratio:                f32, // TODO: x/y
}

Axis :: enum {H=0, V=1,
              X=0, Y=1}
AXIS :: [2]Axis{.X, .Y} // because `for axis in Axis` iterates 4 times :(

Axis_Set :: bit_set[Axis]

Texture :: struct {
	pixels: []RGBA,
	size:   Vec2i,
}

Mouse_Button :: enum u8 {
	Left, Right, Middle,
}

// Per frame input
Frame_Input :: struct {

	mouse_pos:     Vec2i,
	mouse_down:    bit_set[Mouse_Button], // mouse buttons that are currently down
	mouse_changed: bit_set[Mouse_Button], // button edges for global mouse queries; snapshot capture infers edges from mouse_down
	mouse_wheel:   Vec2f,

	time:          int,
}

@(private)
ELEMENT_CAPACITY :: 10000

Context :: struct {
	allocator:         mem.Allocator,

	elements:          hm.Static_Handle_Map(ELEMENT_CAPACITY, Element, Element_Handle),
	element_curr:      Element_Handle,
	element_root:      Element_Handle,
	element_keys:      [ELEMENT_CAPACITY]Element_Key,

	match_next:        [ELEMENT_CAPACITY]Element_Handle, // per-parent previous-sibling cursor
	match_fallback:    Match_Fallback_State,

	draw_reqs_prev:    [dynamic]Draw_Request, // Used for memoized elements; rotated at frame begin
	draw_reqs:         [dynamic]Draw_Request,

	animations:        hm.Static_Handle_Map(1000, Animation, Animation_Handle),
	frame_anims:       [dynamic]Animation_Frame_Data,
	frame_anims_prev:  [dynamic]Animation_Frame_Data,

	using frame_input: Frame_Input,
	pointer:           Pointer_State,

	element_hover:     Element_Handle,
}
ctx: Context

Element_Flag  :: enum u8 {Non_Interactable, Capture_Wheel, Position_Absolute}
Element_Flags :: bit_set[Element_Flag]

// Element data user sets during frame or callbacks
Element_Frame_Input :: struct {
	_found:       bool,             // was the element present in this frame? TODO: could use frame count

	flags:        Element_Flags,
	allow_overflow: bool,
	capture_modifiers: Pointer_Modifiers,
	capture_buttons: bit_set[Mouse_Button],

	using place:  Placement,

	// 0 = fully opaque (default)
	// 1 = fully transparent
	//
	// The element's subtree is rendered to an offscreen surface and composited back with this alpha
	transparency: f32,

	layout:       [2]struct {cb: proc (), deps: Axis_Set},
	effect:       proc (),
	cleanup:      proc (),
	subtree:      proc (),

	anim_frame:   u32, // 1-based index into the sparse animation inputs; 0 means no animation inputs
}

// Element data derived from inputs, layout, etc.
Element_Frame_Derived :: struct {

	child_first:    Element_Handle,       // can be zero—no children
	child_last:     Element_Handle,       // can be zero—no children
	next, prev:     Element_Handle,       // can be zero—siblings

	draw_first:     Draw_Request_Handle,
	draw_last:      Draw_Request_Handle,
	draw_frame_end: Draw_Request_Handle, // Last draw request called before layout/effect callbacks

	pos_ref:        Vec2i,   // pos of the element's bounds (including margin) on the parent's ref plane (pixels, default 0,0)
	pos_rel:        Vec2i,
	pos_set:        [2]bool,

	size_ref:       Vec2i,   // bounds of the element (outer size, including margin) — the "space" this element occupies in the parent (pixels)
	size_set:       [2]bool,

	solved:         [2]bool,
	prevent_destroy: bool,

	pos_screen:     Maybe(Vec2i),   // pos of the element's box (excluding margin) on screen/world (calculated in frame_end after layout solve, available for draw commands)

	derived_transparency: f32,

	mouse_in:       bool,
}

Element_Frame_Data :: struct {
	using input:   Element_Frame_Input,
	using derived: Element_Frame_Derived,
}

// Internal state for each element node.
// Stored in `ctx.elements`
Element :: struct {
	loc:           Source_Code_Location, // element_push call location
	data_ptr:      rawptr,               // ptr to user component state

	using handle:  Element_Handle,       // self
	parent:        Element_Handle,       // can be zero—root

	memos:         [dynamic]Memo,
	memo_curr:     Maybe(^Memo),
	memo:          Maybe(^Memo),

	last_frame:    Element_Frame_Data,
	using frame:   Element_Frame_Data,
	anims:         [Animation_Property]Animation_Handle,
}
Element_Handle :: struct {idx, gen: u32} // index to `ctx.elements`
Element_Key :: struct {type: typeid, user: u64}

Memo :: struct {
	id:       u64,
	data_id:  u64,
	_found:   bool, // TODO: could use frame count
	el_first: Element_Handle,
	el_last:  Element_Handle,
}

init :: proc (allocator := context.allocator) {

	ctx.allocator = allocator

	ctx.draw_reqs         = make([dynamic]Draw_Request, allocator)
	ctx.draw_reqs_prev    = make([dynamic]Draw_Request, allocator)
	ctx.frame_anims       = make([dynamic]Animation_Frame_Data, allocator)
	ctx.frame_anims_prev  = make([dynamic]Animation_Frame_Data, allocator)
	ctx.pointer.queued    = make([dynamic]Pointer_Event, allocator)
	ctx.pointer.delivered = make([dynamic]Pointer_Delivery, allocator)

	ctx.element_root = hm.add(&ctx.elements, Element{})
	ctx.element_curr = ctx.element_root

	root := element_get_assert(ctx.element_root)
	root.handle = ctx.element_root

	return
}

shutdown :: proc () {
	it := hm.iterator_make(&ctx.elements)
	for el, _ in hm.iterate(&it) {
		_element_destroy(el)
	}
	delete(ctx.draw_reqs)
	delete(ctx.draw_reqs_prev)
	delete(ctx.frame_anims)
	delete(ctx.frame_anims_prev)
	when MATCH_FALLBACK != .scan {
		_match_fallback_shutdown()
	}
	delete(ctx.pointer.queued)
	delete(ctx.pointer.delivered)
	ctx = {}
}


@private
_element_push :: proc (type: typeid, type_size, type_align: int, user_id: u64, loc := #caller_location) -> (state: rawptr)
{
	parent := element_curr(loc)
	key := Element_Key{type, user_id}
	el: ^Element

	search: {
		// Only skip the matched prefix; out-of-order and duplicate IDs still
		// search the remaining siblings for the first unmatched element.
		cursor := &ctx.match_next[parent.handle.idx]
		child_id := cursor^
		for child in element_get(child_id) {
			if !child._found {
				if ctx.element_keys[child_id.idx] == key {
					cursor^ = child.last_frame.next
					el = child
					break search
				}
				break
			}
			child_id = child.last_frame.next
			cursor^ = child_id
		}
		when MATCH_FALLBACK == .scan {
			for child in element_get(child_id) {
				defer child_id = child.last_frame.next

				if ctx.element_keys[child_id.idx] == key && !child._found {
					el = child
					break search
				}
			}
		} else {
			if child_id != {} {
				if candidate := _match_child_fallback(parent.handle, child_id, key); candidate != nil {
					el = candidate
					break search
				}
			}
		}

		// Not found—create a new element

		bytes, alloc_err := runtime.mem_alloc(type_size, type_align, allocator=ctx.allocator)
		assert(alloc_err == .None)

		handle, add_ok := hm.add(&ctx.elements, Element{
			loc      = loc,
			memos    = make([dynamic]Memo, allocator=ctx.allocator),
			parent   = parent.handle,
			data_ptr = raw_data(bytes),
		})
		// TODO: how to handle errors?
		assert(add_ok)
		ctx.element_keys[handle.idx] = key
		ctx.match_next[handle.idx] = {}
		when MATCH_FALLBACK != .scan {
			_match_fallback_reset_parent(handle.idx)
		}
		el = element_get_assert(handle)
	}

	_element_attach_after(el, parent.child_last)

	ctx.element_curr = el
	el._found        = true
	state            = el.data_ptr
	assert(type_size == 0 || state != nil)

	// Add to memo if called in one
	el.memo = parent.memo_curr
	if memo, has_memo := el.memo.?; has_memo {
		if _, has_first := element_get(memo.el_first); !has_first {
			memo.el_first = el
		}
		memo.el_last = el
	}

	for &m in el.memos {
		m._found = false
	}

	return
}

element_push :: #force_inline proc ($T: typeid, #any_int id: u64 = 0, loc := #caller_location) -> ^T {
	ptr := _element_push(T, size_of(T), align_of(T), id, loc)
	return (^T)(ptr)
}

element_pop :: proc () {

	el := element_curr()

	// Mark end of draw requests called before callbacks (need to be copied for memoized elements)
	el.draw_frame_end = el.draw_last

	_element_animate_props(el)

	// switch current element to parent
	ctx.element_curr = element_parent()
}

element_begin :: element_push
element_end   :: element_pop

@(deferred_none=element_pop)
element :: #force_inline proc ($T: typeid, #any_int id: u64 = 0, loc := #caller_location) -> ^T {
	ptr := _element_push(T, size_of(T), align_of(T), id, loc)
	return (^T)(ptr)
}

_element_attach_after :: proc (el: ^Element, handle: Element_Handle) {

	parent := element_parent(el)

	if handle == {} {
		// Prepend
		if first, has_first := element_get(parent.child_first); has_first {
			first.prev, el.next = el, first
			if next, has_next := element_get(el.next); has_next {
				next.prev = el
			}
		}
		if parent.child_first == parent.child_last {
			parent.child_last = el
		}
		parent.child_first = el
	}
	else if prev, has_prev := element_get(handle); has_prev && handle != parent.child_last && prev._found {
		// Append after handle
		el.prev, prev.next, el.next = prev, el, prev.next
		if next, has_next := element_get(el.next); has_next {
			next.prev = el
		}
	}
	else if last, has_last := element_get(parent.child_last); has_last {
		// Append last
		el.prev, last.next = last, el
		parent.child_last = el
	}
	else {
		// First child
		parent.child_first = el
		parent.child_last  = el
	}
}

@private
_element_check_destroy :: proc (el: ^Element) {

	if !el._found {
		_pointer_cancel_target(el.handle)
		// Prevent destroy if there are exit animations running
		// - but only if the tree above is still present
		prevent_destroy: bool
		if parent, has_parent := element_get(el.parent); has_parent && parent._found {
			prevent_destroy |= parent.prevent_destroy
			prevent_destroy |= _element_has_exit_animations(el)
		}

		if prevent_destroy {
			el.prevent_destroy = true
			_element_copy_last_frame_data(el)
			_element_attach_after(el, el.last_frame.prev)
			flag(.Non_Interactable, el)
			_element_animate_exit(el)
			_element_animate_props(el)
		} else {
			_element_destroy(el)
		}
	}

	// Visit children up to another subtree
	if el.subtree == nil {
		child_id := el.last_frame.child_first
		for child in element_get(child_id) {
			_element_check_destroy(child)
			child_id = child.last_frame.next
		}
	}
}

@private
_element_destroy :: proc (el: ^Element) {

	if el._found {
		call_element_callback(el, el.cleanup)
	} else {
		call_element_callback(el, el.last_frame.cleanup)
	}

	// Free data
	delete(el.memos)
	free(el.data_ptr, ctx.allocator)

	// Remove any pending animations
	for a in el.anims {
		hm.remove(&ctx.animations, a)
	}

	// Free self
	hm.remove(&ctx.elements, el)
}


memo_begin :: proc (#any_int data_id: u64, #any_int memo_id: u64 = 0, loc := #caller_location) -> (changed: bool) {

	el := element_curr(loc)
	assert(el.memo_curr == nil, loc=loc)

	memo: ^Memo
	memo_search: {
		for &m in el.memos do if !m._found && m.id == memo_id {
			// Found matching memo
			memo = &m

			changed = memo.data_id != data_id

			if changed {
				// Data changes invalidates stored elements
				// and they need to be collected again
				memo.el_first, memo.el_last = {}, {}
			} else {
				// Add memoized children elements to current element

				child_id := memo.el_first
				for child in element_get(child_id) {
					_memo_visit_nested_element(child)
					if child_id == memo.el_last do break
					child_id = child.last_frame.next
				}
			}

			break memo_search
		}

		// Create new memo
		append(&el.memos, Memo{id=memo_id}, loc)
		memo = &el.memos[len(el.memos)-1]

		changed = true
	}

	memo._found  = true
	memo.data_id = data_id

	el.memo_curr = memo

	return
}
memo_end :: proc (#any_int data_id: u64, #any_int memo_id: u64 = 0, loc := #caller_location) {
	el := element_curr(loc)
	assert(el.memo_curr != nil, loc=loc)
	el.memo_curr = nil
}
@(deferred_in=memo_end)
memo :: proc (#any_int data_id: u64, #any_int memo_id: u64 = 0, loc := #caller_location) -> bool {
	return memo_begin(data_id, memo_id, loc)
}

@private
_memo_visit_nested_element :: proc (h: Element_Handle) -> bool {
	el := element_get(h) or_return

	_element_copy_last_frame_data(el)
	_element_attach_after(el, el.last_frame.prev)
	_element_animate_props(el)

	child_id := el.last_frame.child_first
	for child in element_get(child_id) {
		_memo_visit_nested_element(child)
		child_id = child.last_frame.next
	}

	return true
}

_element_copy_last_frame_data :: proc (el: ^Element) {

	// Copy prev frame input data
	el.input = el.last_frame.input
	if el.anim_frame != 0 {
		// These indices refer to different buffers. Exit replay mutates the copy.
		append(&ctx.frame_anims, ctx.frame_anims_prev[el.anim_frame-1])
		el.anim_frame = u32(len(ctx.frame_anims))
	}

	// Copy draw requests from previous frame
	// Ignoring the ones from layout/effect callbacks
	if el.last_frame.draw_frame_end != {} {
		draw_id := el.last_frame.draw_first
		for d in draw_get_last_frame(draw_id) {
			draw(d^, el)
			if draw_id == el.last_frame.draw_frame_end do break
			draw_id = d.next
		}
		el.draw_frame_end = el.draw_last
	}
}


// Set the next frame's time, wheel, and (in snapshot mode) pointer state.
frame_set_input :: proc (input: Frame_Input) {
	ctx.frame_input = input
}

frame_begin :: proc () {
	trace("Frame Begin")

	assert(ctx.element_curr == ctx.element_root)

	_pointer_frame_begin()

	when MATCH_FALLBACK != .scan {
		_match_fallback_reset()
	}

	for it := hm.iterator_make(&ctx.elements); el, handle in hm.iterate(&it) {
		ctx.match_next[handle.idx] = el.child_first
		el.last_frame, el.frame = el.frame, {}
	}

	ctx.draw_reqs_prev, ctx.draw_reqs = ctx.draw_reqs, ctx.draw_reqs_prev
	clear(&ctx.draw_reqs)
	ctx.frame_anims_prev, ctx.frame_anims = ctx.frame_anims, ctx.frame_anims_prev
	clear(&ctx.frame_anims)

	root := element_root()
	root._found = true
	// The root is never pushed, so reset its memos here.
	for &m in root.memos do m._found = false
}

frame_end :: proc () {
	trace("Frame End")

	assert(ctx.element_curr == ctx.element_root)

	root := element_root()

	_element_check_destroy(root)

	// Root has no parent; its ref_size comes from the user-set size only.
	// Percentages on the root resolve against 0 (i.e. zero).
	root.size_ref   = size_vec_to_pixel(root.size, 0)
	root.size_set   = true
	root.pos_set    = true
	root.pos_screen = 0

	_solve_layout(root)

	update_screen_rect_and_mouse()

	{
		trace("Call Effects")

		it := hm.iterator_make(&ctx.elements)
		for el, _ in hm.iterate(&it) {
			call_element_callback(el, el.effect)
		}
	}
}

_solve_layout :: proc (el: ^Element) #no_bounds_check {

	visit(el, Axis.X)
	visit(el, Axis.Y)

	// Visit children
	child_id := el.child_first
	for child in element_get(child_id) {
		_solve_layout(child)
		child_id = child.next
	}

	visit :: proc (el: ^Element, axis: Axis) {

		assert(el._found, "Should be found at this point")

		if el.solved[axis] do return
		el.solved[axis] = true

		is_top_down  := _element_size_is_top_down(el, axis)
		is_bottom_up := _element_size_is_bottom_up(el, axis)
		content_with_parent_limits := is_top_down && _element_size_prefers_content(el, axis)

		// Visit parent dep
		if is_top_down {
			visit(element_parent(el), axis)
		}

		// Visit children deps
		if is_bottom_up {
			child_id: Element_Handle
			for child in each_element_layout_child(el, &child_id) {
				if !_element_size_is_top_down(child, axis) {
					visit(child, axis)
				}
			}
		}

		// Visit self—other axis
		if el.layout[axis].cb != nil && perp(axis) in el.layout[axis].deps {
			visit(el, perp(axis))

			child_id: Element_Handle
			for child in each_element_layout_child(el, &child_id) {
				visit(child, perp(axis))
			}
		}

		if !el.size_set[axis] {
			el.size_set[axis] = true
			el.size_ref[axis] = (el.size[axis].(int) or_else 0) +
			                    lt(el.margin)[axis] +
			                    rb(el.margin)[axis]

			if is_top_down && !content_with_parent_limits {
				_element_set_ref_size(el, axis, _element_parent_ref_size(el, axis))
			}
			else if is_bottom_up {
				content := el.size_ref[axis]
				insets := lt(el.margin)[axis]  + rb(el.margin)[axis] +
				          lt(el.padding)[axis] + rb(el.padding)[axis]
				if is_top_down {
					content = max(content, insets)
				}
				child_id: Element_Handle
				has_content := false
				for child in each_element_layout_child(el, &child_id) {
					has_content = true
					if _element_size_is_top_down(child, axis) {
						// Use the child's intrinsic contribution before resolving its parent-relative size.
						content = max(content, _element_intrinsic_bounds(child, axis) + insets)
						continue
					}

					assert(child.size_set[axis])
					content = max(content, element_bounds(child, axis) + insets)
				}
				if is_top_down || has_content {
					_element_set_ref_size(el, axis, content)
				}
			}
		} else if content_with_parent_limits {
			// A parent layout may have assigned bounds before this axis was visited.
			_element_set_ref_size(el, axis, el.size_ref[axis])
		}

		if is_bottom_up {
			// bottom up layout can change size
			call_element_callback(el, el.layout[axis].cb)
			_animate_size(el, axis)
			_element_handle_subtree(el)
		} else {
			_animate_size(el, axis)
			_element_handle_subtree(el)
			call_element_callback(el, el.layout[axis].cb)
		}
	}
}

_element_handle_subtree :: proc (el: ^Element) {
	if el.solved == true && el.subtree != {} {

		call_element_callback(el, el.subtree)

		// Check for removed children now that new subtree structure is known
		child_id := el.last_frame.child_first
		for child in element_get(child_id) {
			defer child_id = child.last_frame.next
			_element_check_destroy(child)
		}
	}
}

_element_size_is_top_down :: proc (el: ^Element, axis: Axis) -> bool #no_bounds_check {
	#partial switch _ in el.size[axis] {case Fill, f32: return true}
	#partial switch _ in el.min[axis]  {case Fill, f32: return true}
	#partial switch _ in el.max[axis]  {case Fill, f32: return true}
	return false
}
_element_size_prefers_content :: proc (el: ^Element, axis: Axis) -> bool #no_bounds_check {
	#partial switch _ in el.size[axis] {case nil, Content: return true} // nil defaults to Content
	return false
}

_element_size_is_bottom_up :: proc (el: ^Element, axis: Axis) -> bool #no_bounds_check {
	if _element_size_prefers_content(el, axis) do return true
	#partial switch _ in el.min[axis]  {case Content: return true}
	#partial switch _ in el.max[axis]  {case Content: return true}
	return el.layout[axis].cb != nil && axis in el.layout[axis].deps // layout callback should know the size of it's children
}

// Intrinsic derived only from fixed/content sizing and padding/margin.
// Does not include custom layout.
_element_intrinsic_bounds :: proc(el: ^Element, axis: Axis) -> int {

	content: int
	child_id: Element_Handle
	for child in each_element_layout_child(el, &child_id) {
		content = max(content, _element_intrinsic_bounds(child, axis))
	}

	content += lt(el.padding)[axis] + rb(el.padding)[axis] +
	           lt(el.margin)[axis]  + rb(el.margin)[axis]

	size, minimum, maximum: int

	#partial switch v in el.size[axis] {
	case int: size = v + lt(el.margin)[axis] + rb(el.margin)[axis]
	case:     size = content
	}

	#partial switch v in el.min[axis] {
	case int:     minimum = v
	case Content: minimum = content
	case:         minimum = size
	}

	#partial switch v in el.max[axis] {
	case int:     maximum = v
	case Content: maximum = content
	case:         maximum = size
	}

	return clamp(size, minimum, maximum)
}

_element_parent_ref_size :: proc (el: ^Element, axis: Axis, parent: ^Element = nil) -> int {
	parent := parent if parent != nil else element_parent(el)
	assert(parent.size_set[axis])
	return element_box_size(parent, axis) if .Position_Absolute in el.flags else element_inner_bounds(parent, axis)
}

// Space a layout callback can use for wrapping. Content with a parent-relative
// limit may have measured smaller than the space available for arranging it.
// Other sizing rules use the currently resolved inner bounds.
@(require_results)
element_inner_available_bounds :: proc (h: Element_Handle = {}, axis: Axis, loc := #caller_location) -> int {
	axis_bounds_check(axis, loc)
	el := element_get_or_curr(h, loc)
	if _element_size_prefers_content(el, axis) && _element_size_is_top_down(el, axis) {
		parent := element_parent(el, loc)
		if parent.size_set[axis] {
			parent_ref := _element_parent_ref_size(el, axis, parent)
			available := _placement_calc_ref_size(el, axis, parent_ref, parent_ref)
			return _placement_ref_to_box_size(el, axis, available) - lt(el.padding)[axis] - rb(el.padding)[axis]
		}
	}
	return element_inner_bounds(el, axis, loc)
}

_element_set_ref_size :: proc (el: ^Element, axis: Axis, ref: int) #no_bounds_check {
	if _element_size_prefers_content(el, axis) && _element_size_is_top_down(el, axis) {
		// Relative limits use the parent's available space, not the measured or assigned content size.
		parent := element_parent(el)
		el.size_ref[axis] = ref
		if parent.size_set[axis] {
			el.size_ref[axis] = _placement_calc_ref_size(el, axis, _element_parent_ref_size(el, axis, parent), ref)
		}
	} else {
		el.size_ref[axis] = _placement_calc_ref_size(el, axis, ref, ref)
	}
	el.size_set[axis] = true
}

call_element_callback :: proc (el: Element_Handle, cb: proc (), loc := #caller_location) {
	if cb == nil do return
	prev_el := ctx.element_curr
	ctx.element_curr = el
	element_get_assert(el, loc)
	cb()
	ctx.element_curr = prev_el
}

update_screen_rect_and_mouse :: proc () {

	trace("Screen/Interation update")

	ctx.element_hover = {}

	root := element_root()

	// Iterate in reverse order as
	// later children are rendered on top of previous
	_visit(root.child_last, check_mouse=true)

	_visit :: proc (h: Element_Handle, check_mouse: bool) -> bool {

		el     := element_get(h) or_return
		parent := element_parent(el)

		parent_size := .Position_Absolute in el.flags \
		               	? element_box_size(parent) \
		               	: element_inner_bounds(parent)

		el.pos_rel = el.pos_ref +
		             _placement_calc_rel_pos(el, parent_size, element_box_size(el)) +
		             -lt(el.margin) // ignore margin for now as we are animating pos_rel

		_animate_pos(el)

		pos_screen := parent.pos_screen.? +
		              el.pos_rel +
		              lt(el.margin)

		if .Position_Absolute not_in el.flags {
			pos_screen += lt(parent.padding)
		}

		el.pos_screen = pos_screen

		el.mouse_in = check_mouse && .Non_Interactable not_in el.flags &&
		              rect_contains(element_screen_rect(el), ctx.mouse_pos)

		if el.mouse_in {
			ctx.element_hover = el
		}


		_visit(el.child_last, check_mouse=el.mouse_in)

		_visit(el.prev, check_mouse=check_mouse && !el.mouse_in)

		return true
	}
}


@(require_results)
element_curr :: proc (loc := #caller_location) -> ^Element {
	return element_get_assert(ctx.element_curr, loc)
}
@(require_results)
element_root :: proc (loc := #caller_location) -> ^Element {
	return element_get_assert(ctx.element_root, loc)
}

@(require_results)
element_get :: #force_inline proc (handle: Element_Handle) -> (el: ^Element, ok: bool) #optional_ok {
	return hm.get(&ctx.elements, handle)
}
element_get_assert :: #force_inline proc (handle: Element_Handle, loc := #caller_location) -> ^Element {
	el, ok := hm.get(&ctx.elements, handle)
	assert(ok, loc=loc)
	return el
}
@(require_results)
element_get_or_curr :: #force_inline proc (h: Element_Handle = {}, loc := #caller_location) -> ^Element {
	h := ctx.element_curr if h == {} else h
	return element_get_assert(h, loc)
}

// Get a live element's key after validating the handle generation.
@(require_results)
element_key :: proc (h: Element_Handle = {}, loc := #caller_location) -> Element_Key {
	el := element_get_or_curr(h, loc)
	return ctx.element_keys[el.handle.idx]
}

element_display_write  :: proc (i: ^int, buf: []byte, el: ^Element, loc := #caller_location) -> bool {
	assert(el != nil, "Expected an element to format", loc=loc)

	if !hm.is_valid(ctx.elements, el.handle) do return false
	key := ctx.element_keys[el.handle.idx]
	_ = runtime.write_rune(i, buf, '<') or_return
	runtime.write_typeid(i, buf, key.type) or_return

	if key.user != 0 {
		runtime.write_string(i, buf, " id=") or_return
		runtime.write_u64(i, buf, key.user) or_return
	}

	if el.loc != {} {
		runtime.write_string(i, buf, " loc=") or_return
		runtime.write_caller_location(i, buf, el.loc) or_return
	}

	_ = runtime.write_rune(i, buf, '>') or_return

	return true
}
element_display_writer  :: proc (w: io.Writer, el: ^Element, n_written: ^int = nil, loc := #caller_location) -> (n: int, err: io.Error) {
	buf: [1024]byte; i: int
	element_display_write(&i, buf[:], el, loc=loc)
	return io.write_full(w, buf[:i])
}
element_display_builder  :: proc (sb: ^strings.Builder, el: ^Element, loc := #caller_location) -> int {
	buf: [1024]byte; i: int
	element_display_write(&i, buf[:], el, loc=loc)
	return strings.write_bytes(sb, buf[:i], loc=loc)
}
@(require_results)
element_display_string :: proc (el: ^Element, allocator := context.allocator, loc := #caller_location) -> (string, bool) #optional_ok {
	sb := strings.builder_make(allocator, loc=loc)
	n := element_display_builder(&sb, el, loc=loc)
	return strings.to_string(sb), n > 0
}
element_display :: proc {element_display_write, element_display_writer, element_display_builder, element_display_string}
element_print :: proc (el: ^Element, loc := #caller_location) {
	buf: [1024]byte; i: int
	element_display_write(&i, buf[:], el, loc=loc)
	runtime.print_string(string(buf[:i]))
}

@(require_results)
element_state_safe :: proc ($T: typeid, h: Element_Handle = {}, loc := #caller_location) -> (^T, bool) {
	el := element_get_or_curr(h, loc)
	if ctx.element_keys[el.handle.idx].type == typeid_of(T) {
		return (^T)(el.data_ptr), true
	}
	return nil, false
}
element_state :: proc ($T: typeid, h: Element_Handle = {}, loc := #caller_location) -> ^T {
	s, ok := element_state_safe(T, h, loc)
	assert(ok, "Element doesn't match desired state type", loc)
	return s
}
element_parent_state :: proc ($T: typeid, h: Element_Handle = {}, loc := #caller_location) -> ^T {
	el := element_get_or_curr(h, loc)
	return element_state(T, element_parent(el, loc), loc)
}
element_lookup_state_safe :: proc ($T: typeid, h: Element_Handle = {}, loc := #caller_location) -> (^T, bool) {
	h := ctx.element_curr if h == {} else h
	for el in element_get(h) {
		defer h = el.parent
		s := element_state_safe(T, el, loc) or_continue
		return s, true
	}
	return nil, false
}
element_lookup_state :: proc ($T: typeid, h: Element_Handle = {}, loc := #caller_location) -> ^T {
	s, ok := element_lookup_state_safe(T, h, loc)
	assert(ok, "No element matching desired state type up the tree", loc)
	return s
}

// Read-only identity of an element, independent of its layout and input state.
@(require_results)
element_matches :: proc ($T: typeid, id: Maybe(u64) = nil, h: Element_Handle = {}, loc := #caller_location) -> bool {
	el := element_get_or_curr(h, loc)
	key := ctx.element_keys[el.handle.idx]
	return key.type == typeid_of(T) && (id == nil || key.user == id.?)
}

@(require_results)
element_parent :: proc (h: Element_Handle = {}, loc := #caller_location) -> ^Element {
	return element_get_assert(element_get_or_curr(h, loc).parent, loc)
}

@(require_results)
element_first_child :: proc (h: Element_Handle = {}, loc := #caller_location) -> (child: ^Element, ok: bool) #optional_ok {
	return element_get(element_get_or_curr(h, loc).child_first)
}

@require_results
each_element_child :: proc (el: ^Element, prev: ^Element_Handle) -> (next: ^Element, ok: bool) {

	if prev == nil do return

	next_id := el.child_first
	if prev_el, has_prev := element_get(prev^); has_prev {
		next_id = prev_el.next
	}

	prev^ = next_id
	return element_get(next_id)
}
@require_results
element_has_children :: proc (el: ^Element) -> bool {
	_ = each_element_child(el, &({})) or_return
	return true
}

@require_results
each_element_layout_child :: proc (el: ^Element, prev: ^Element_Handle) -> (next: ^Element, ok: bool) {

	next, ok = each_element_child(el, prev)

	// Skip elements that shouldn't be touched by layout
	if ok && .Position_Absolute in next.flags {
		next, ok = each_element_layout_child(el, prev)
	}

	return
}
@require_results
element_has_layout_children :: proc (el: ^Element) -> bool {
	_ = each_element_layout_child(el, &({})) or_return
	return true
}

@(require_results)
_find_child_by_typeid :: proc (type: typeid, el: ^Element) -> (^Element, bool) {
	child_id := el.child_first
	for child in element_get(child_id) {
		defer child_id = child.next
		if ctx.element_keys[child_id.idx].type == type do return child, true
	}
	return {}, false
}
@(require_results)
element_find_child :: proc ($T: typeid, h: Element_Handle = {}, loc := #caller_location) -> (child: ^Element, state: ^T, ok: bool) {
	el := element_get_or_curr(h, loc)
	child = _find_child_by_typeid(T, el) or_return
	state = cast(^T)child.data_ptr
	ok    = true
	return
}
element_find_child_assert :: proc ($T: typeid, h: Element_Handle = {}, loc := #caller_location) -> (child: ^Element, state: ^T) {
	ok: bool
	child, state, ok = element_find_child(T, h, loc)

	if !ok {
		@(cold)
		internal :: proc (T: typeid, h: Element_Handle, loc: runtime.Source_Code_Location) {
			p := context.assertion_failure_proc
			if p == nil {
				p = runtime.default_assertion_failure_proc
			}
			buf: [1024]byte
			i: int
			element_display_write(&i, buf[:], element_get_or_curr(h, loc), loc)
			_ = runtime.write_string(&i, buf[:], " requires a direct child of <")
			_ = runtime.write_typeid(&i, buf[:], T)
			_ = runtime.write_string(&i, buf[:], "> but not found")
			p("runtime assertion", string(buf[:i]), loc)
		}
		internal(typeid_of(T), h, loc)
	}

	return
}


_placement_calc_ref_size :: proc {_placement_calc_ref_size_axis, _placement_calc_ref_size_vec}
_placement_calc_ref_size_vec :: proc (place: Placement, parent, content: Vec2i) -> Vec2i #no_bounds_check {
	return {_placement_calc_ref_size_axis(place, .X, parent.x, content.x),
	        _placement_calc_ref_size_axis(place, .Y, parent.y, content.y)}
}
_placement_calc_ref_size_axis :: proc (place: Placement, axis: Axis, parent, content: int) -> int #no_bounds_check {

	size, minimum, maximum: int

	switch v in place.size[axis] {
	case f32:     size = int(f32(parent) * v)
	case int:     size = v
	case nil:     size = content
	case Content: size = content
	case Fill:    size = parent
	}

	switch v in place.min[axis] {
	case f32:     minimum = int(f32(parent) * v)
	case int:     minimum = v
	case nil:     minimum = size
	case Content: minimum = content
	case Fill:    minimum = parent
	}

	switch v in place.max[axis] {
	case f32:     maximum = int(f32(parent) * v)
	case int:     maximum = v
	case nil:     maximum = size
	case Content: maximum = content
	case Fill:    maximum = parent
	}

	return clamp(size, minimum, maximum)
}

_placement_ref_to_box_size :: proc {_placement_ref_to_box_size_axis, _placement_ref_to_box_size_vec}
_placement_ref_to_box_size_vec :: proc (place: Placement, size: Vec2i) -> Vec2i #no_bounds_check {
	return {_placement_ref_to_box_size_axis(place, .X, size.x),
	        _placement_ref_to_box_size_axis(place, .Y, size.y)}
}
_placement_ref_to_box_size_axis :: proc (place: Placement, axis: Axis, size: int) -> int #no_bounds_check {
	return size - lt(place.margin)[axis] - rb(place.margin)[axis]
}

_placement_calc_rel_pos :: proc (place: Placement, parent, size: Vec2i) -> Vec2i #no_bounds_check {
	return -size_vec_to_pixel(place.origin, size) +
	       size_vec_to_pixel(place.pos, parent) +
	       lt(place.margin)
}

element_set_pos :: proc {element_set_pos_vec, element_set_pos_axis}
element_set_pos_vec :: proc (h: Element_Handle, v: Vec2i, loc := #caller_location) {
	el := element_get_assert(h, loc)
	el.pos_ref = v
	el.pos_set = true
}
element_set_pos_axis :: proc (h: Element_Handle, axis: Axis, v: int, loc := #caller_location) {
	el := element_get_assert(h, loc)
	el.pos_ref[axis] = v
	el.pos_set[axis] = true
}
element_set_left :: proc (h: Element_Handle, v: int, loc := #caller_location) {
	el := element_get_assert(h, loc)
	el.pos_ref.x = v
	el.pos_set.x = true
}
element_set_top :: proc (h: Element_Handle, v: int, loc := #caller_location) {
	el := element_get_assert(h, loc)
	el.pos_ref.y = v
	el.pos_set.y = true
}

element_pos :: proc {element_pos_vec, element_pos_axis}
@(require_results)
element_pos_vec :: proc (h: Element_Handle = {}, loc := #caller_location) -> Vec2i {
	return {element_pos(h, Axis.X, loc), element_pos(h, Axis.Y, loc)}
}
@(require_results)
element_pos_axis :: proc (h: Element_Handle = {}, axis: Axis, loc := #caller_location) -> int {
	el := element_get_or_curr(h, loc)
	return el.pos_ref[axis] if el.pos_set[axis] else el.last_frame.pos_ref[axis]
}

element_screen_pos :: proc {element_screen_pos_vec, element_screen_pos_axis}
@(require_results)
element_screen_pos_vec :: proc (h: Element_Handle = {}, loc := #caller_location) -> Vec2i {
	el := element_get_or_curr(h, loc)
	return el.pos_screen.? or_else el.last_frame.pos_screen.?
}
@(require_results)
element_screen_pos_axis :: proc (h: Element_Handle = {}, axis: Axis, loc := #caller_location) -> int #no_bounds_check {
	return element_screen_pos(h, loc)[axis]
}

@(require_results)
element_screen_rect :: proc (h: Element_Handle = {}, loc := #caller_location) -> Rect {
	return {element_screen_pos(h, loc), element_box_size(h, loc)}
}

// Read the element's declared sizing rule for the current frame, not its resolved bounds.
@(require_results)
element_size_rule :: proc (axis: Axis, h: Element_Handle = {}, loc := #caller_location) -> Sizing {
	axis_bounds_check(axis, loc)
	return element_get_or_curr(h, loc).size[axis]
}

// element_box_size returns the element's box size (excluding margin). This is what gets drawn.
element_box_size :: proc {element_box_size_vec, element_box_size_axis}
@(require_results)
element_box_size_vec :: proc (h: Element_Handle = {}, loc := #caller_location) -> Vec2i {
	return {element_box_size(h, Axis.X, loc), element_box_size(h, Axis.Y, loc)}
}
@(require_results)
element_box_size_axis :: proc (h: Element_Handle = {}, axis: Axis, loc := #caller_location) -> int #no_bounds_check {
	axis_bounds_check(axis, loc)
	el := element_get_or_curr(h, loc)
	if el.size_set[axis] {
		return _placement_ref_to_box_size(el, axis, el.size_ref[axis])
	} else {
		return _placement_ref_to_box_size(el.last_frame, axis, el.last_frame.size_ref[axis])
	}
}

// element_bounds returns the element's outer bounds (including margin). This is the space the
// element occupies in its parent. Equivalent to element_size.
element_bounds :: proc {element_bounds_vec, element_bounds_axis}
@(require_results)
element_bounds_vec :: proc (h: Element_Handle = {}, loc := #caller_location) -> Vec2i {
	return {element_bounds(h, Axis.X, loc), element_bounds(h, Axis.Y, loc)}
}
@(require_results)
element_bounds_axis :: proc (h: Element_Handle = {}, axis: Axis, loc := #caller_location) -> int #no_bounds_check {
	axis_bounds_check(axis, loc)
	el := element_get_or_curr(h, loc)
	return el.size_ref[axis] if el.size_set[axis] else el.last_frame.size_ref[axis]
}

// element_inner_bounds returns the size of the reference plane (inner area) available to children.
// This is the outer bounds minus margin and padding.
element_inner_bounds :: proc {element_inner_bounds_vec, element_inner_bounds_axis}
@(require_results)
element_inner_bounds_vec :: proc (h: Element_Handle = {}, loc := #caller_location) -> Vec2i {
	return {element_inner_bounds(h, Axis.X, loc), element_inner_bounds(h, Axis.Y, loc)}
}
@(require_results)
element_inner_bounds_axis :: proc (h: Element_Handle = {}, axis: Axis, loc := #caller_location) -> int #no_bounds_check {
	axis_bounds_check(axis, loc)
	el := element_get_or_curr(h, loc)
	if el.size_set[axis] {
		return _placement_ref_to_box_size(el, axis, el.size_ref[axis]) -
		       lt(el.padding)[axis] -
		       rb(el.padding)[axis]
	} else {
		return _placement_ref_to_box_size(el.last_frame, axis, el.last_frame.size_ref[axis]) -
		       lt(el.last_frame.padding)[axis] -
		       rb(el.last_frame.padding)[axis]
	}
}

element_set_bounds :: proc {element_set_bounds_vec, element_set_bounds_axis}
element_set_bounds_vec :: proc (h: Element_Handle, v: Vec2i, loc := #caller_location) {
	el := element_get_assert(h, loc)
	_element_set_ref_size(el, .X, v.x)
	_element_set_ref_size(el, .Y, v.y)
}
element_set_bounds_axis :: proc (h: Element_Handle, axis: Axis, v: int, loc := #caller_location) {
	axis_bounds_check(axis, loc)
	el := element_get_assert(h, loc)
	_element_set_ref_size(el, axis, v)
}
element_set_width :: proc (h: Element_Handle, v: int, loc := #caller_location) {
	el := element_get_assert(h, loc)
	_element_set_ref_size(el, .X, v)
}
element_set_height :: proc (h: Element_Handle, v: int, loc := #caller_location) {
	el := element_get_assert(h, loc)
	_element_set_ref_size(el, .Y, v)
}

// element_set_inner_bounds sets the element's inner bounds (area for children). The outer bounds
// are auto-computed as inner + margin + padding.
element_set_inner_bounds :: proc {element_set_inner_bounds_vec, element_set_inner_bounds_axis}
element_set_inner_bounds_vec :: proc (h: Element_Handle, v: Vec2i, loc := #caller_location) {
	element_set_inner_bounds_axis(h, .X, v.x, loc)
	element_set_inner_bounds_axis(h, .Y, v.y, loc)
}
element_set_inner_bounds_axis :: proc (h: Element_Handle, axis: Axis, v: int, loc := #caller_location) #no_bounds_check {
	axis_bounds_check(axis, loc)
	el := element_get_assert(h, loc)
	_element_set_ref_size(el, axis, v +
	                                lt(el.margin)[axis] +
	                                rb(el.margin)[axis] +
	                                lt(el.padding)[axis] +
	                                rb(el.padding)[axis])
}

// element_expand_inner_bounds expands the element's inner bounds to at least the given value.
element_expand_inner_bounds :: proc {element_expand_inner_bounds_vec, element_expand_inner_bounds_axis}
element_expand_inner_bounds_vec :: proc (h: Element_Handle, v: Vec2i, loc := #caller_location) {
	element_expand_inner_bounds_axis(h, .X, v.x, loc)
	element_expand_inner_bounds_axis(h, .Y, v.y, loc)
}
element_expand_inner_bounds_axis :: proc (h: Element_Handle, axis: Axis, v: int, loc := #caller_location) {
	axis_bounds_check(axis, loc)
	el := element_get_assert(h, loc)
	_element_set_ref_size(el, axis, max(el.size_ref[axis], v +
	                                    lt(el.margin)[axis] +
	                                    rb(el.margin)[axis] +
	                                    lt(el.padding)[axis] +
	                                    rb(el.padding)[axis]))
}


// Returns `true` on the same frame as the element was first created
@(require_results)
is_init :: proc (h: Element_Handle = {}, loc := #caller_location) -> bool {
	el := element_get_or_curr(h, loc)
	return el.last_frame._found == false
}

@(require_results)
mouse_pos :: proc () -> Vec2i {
	return ctx.mouse_pos
}

@(require_results)
mouse_is_down :: proc (btn: Mouse_Button = .Left) -> bool {
	return btn in ctx.mouse_down
}
@(require_results)
mouse_is_up :: proc (btn: Mouse_Button = .Left) -> bool {
	return btn not_in ctx.mouse_down
}
@(require_results)
mouse_is_pressed :: proc (btn: Mouse_Button = .Left) -> bool {
	return btn in ctx.mouse_down && btn in ctx.mouse_changed
}
@(require_results)
mouse_is_released :: proc (btn: Mouse_Button = .Left) -> bool {
	return btn not_in ctx.mouse_down && btn in ctx.mouse_changed
}
is_mouse_down      :: mouse_is_down
is_mouse_up        :: mouse_is_up
is_mouse_pressed   :: mouse_is_pressed
is_mouse_relseased :: mouse_is_released
mouse_went_down    :: mouse_is_pressed
mouse_went_up      :: mouse_is_released

@(require_results)
is_hovered :: proc (h: Element_Handle = {}) -> bool {
	return element_get_or_curr(h).handle == ctx.element_hover
}
@(require_results)
is_mouse_in :: proc (h: Element_Handle = {}) -> bool {
	return element_get_or_curr(h).last_frame.mouse_in
}
@(require_results)
is_mouse_out :: proc (h: Element_Handle = {}) -> bool {
	return !element_get_or_curr(h).last_frame.mouse_in
}
@(require_results)
is_clicked :: proc (btn: Mouse_Button = .Left, h: Element_Handle = {}) -> bool {
	return pointer_is_clicked(btn, h)
}
@(require_results)
is_pressed :: proc (btn: Mouse_Button = .Left, h: Element_Handle = {}) -> bool {
	return pointer_is_pressed(btn, h)
}
@(require_results)
is_click_in :: proc (btn: Mouse_Button = .Left, h: Element_Handle = {}) -> bool {
	return _pointer_activation_in(btn, _pointer_handle(h), true, false)
}
is_click_inside :: is_click_in
@(require_results)
is_click_out :: proc (btn: Mouse_Button = .Left, h: Element_Handle = {}) -> bool {
	return _pointer_activation_in(btn, _pointer_handle(h), false, false)
}
is_click_outside :: is_click_out
@(require_results)
is_press_in :: proc (btn: Mouse_Button = .Left, h: Element_Handle = {}) -> bool {
	return _pointer_activation_in(btn, _pointer_handle(h), true, true)
}
@(require_results)
is_press_outside :: proc (btn: Mouse_Button = .Left, h: Element_Handle = {}) -> bool {
	return _pointer_activation_in(btn, _pointer_handle(h), false, true)
}
@(require_results)
is_released :: proc (btn: Mouse_Button = .Left, h: Element_Handle = {}) -> bool {
	return pointer_is_released(btn, h)
}
@(require_results)
is_wheel_in :: proc (h: Element_Handle = {}) -> bool {
	target := _pointer_handle(h)
	for delivery in pointer_events() {
		if delivery.target == target {
			if _, ok := delivery.event.(Pointer_Wheel); ok do return true
		}
	}
	return false
}

@(require_results)
wheel_delta_in :: proc (h: Element_Handle = {}) -> (delta: Vec2f) {
	target := _pointer_handle(h)
	for delivery in pointer_events() {
		if delivery.target == target {
			if wheel, ok := delivery.event.(Pointer_Wheel); ok do delta += wheel.delta
		}
	}
	return
}
@(require_results)
wheel_delta_in_axis :: proc (axis: Axis, h: Element_Handle = {}) -> f32 {
	return wheel_delta_in(h)[axis]
}
@(require_results)
wheel_delta_in_x :: proc (h: Element_Handle = {}) -> f32 {
	return wheel_delta_in(h).x
}
@(require_results)
wheel_delta_in_y :: proc (h: Element_Handle = {}) -> f32 {
	return wheel_delta_in(h).y
}
mouse_wheel_delta_in      :: wheel_delta_in
mouse_wheel_delta_in_axis :: wheel_delta_in_axis
mouse_wheel_delta_in_x    :: wheel_delta_in_x
mouse_wheel_delta_in_y    :: wheel_delta_in_y


flag :: proc (f: Element_Flag, h: Element_Handle = {}, loc := #caller_location) {
	el := element_get_or_curr(h, loc)
	el.flags += {f}
}
flags :: proc (f: Element_Flags, h: Element_Handle = {}, loc := #caller_location) {
	el := element_get_or_curr(h, loc)
	el.flags += f
}
captures_wheel    :: proc (h: Element_Handle = {}, loc := #caller_location) {flag(.Capture_Wheel,     h, loc)}
non_interactable  :: proc (h: Element_Handle = {}, loc := #caller_location) {flag(.Non_Interactable,  h, loc)}
position_absolute :: proc (h: Element_Handle = {}, loc := #caller_location) {flag(.Position_Absolute, h, loc)}

// Set whether this element may draw outside its own box for the current frame.
// The viewport, ancestor clips, and explicit draw scissors still apply.
// This does not change layout or hit-testing.
overflow :: proc (visible: bool, h: Element_Handle = {}, loc := #caller_location) {
	element_get_or_curr(h, loc).allow_overflow = visible
}
clipping :: proc (clip: bool, h: Element_Handle = {}, loc := #caller_location) {
	element_get_or_curr(h, loc).allow_overflow = !clip
}
overflow_visible :: proc (h: Element_Handle = {}, loc := #caller_location) {overflow(true, h, loc)}
overflow_hidden  :: proc (h: Element_Handle = {}, loc := #caller_location) {overflow(false, h, loc)}
overflow_clip    :: overflow_hidden


transparency :: proc (alpha: f32 = 0, h: Element_Handle = {}, loc := #caller_location) {
	assert(0 <= alpha && alpha <= 1, loc=loc)
	element_get_or_curr(h, loc).transparency = alpha
}
opacity :: proc (alpha: f32 = 1, h: Element_Handle = {}, loc := #caller_location) {
	transparency(1-alpha, h, loc)
}


size_set          :: proc (v: Sizing_2D,          h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).size = v}
size_px           :: proc (v: Vec2i,              h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).size = {v.x, v.y}}
size_percent      :: proc (v: Vec2f,              h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).size = {v.x, v.y}}
size_fill         :: proc (                       h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).size = FILL}
size_hv           :: proc (x, y: Sizing,          h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).size = {x, y}}
size_w            :: proc (x: Sizing,             h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).size.x = x}
size_w_px         :: proc (x: int,                h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).size.x = x}
size_w_percent    :: proc (x: f32,                h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).size.x = x}
size_w_fill       :: proc (                       h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).size.x = FILL}
size_h            :: proc (y: Sizing,             h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).size.y = y}
size_h_px         :: proc (y: int,                h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).size.y = y}
size_h_percent    :: proc (y: f32,                h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).size.y = y}
size_h_fill       :: proc (                       h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).size.y = FILL}
size_axis         :: proc (axis: Axis, v: Sizing, h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).size[axis] = v}
size_axis_px      :: proc (axis: Axis, v: int,    h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).size[axis] = v}
size_axis_percent :: proc (axis: Axis, v: f32,    h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).size[axis] = v}
size_axis_fill    :: proc (axis: Axis,            h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).size[axis] = FILL}
size              :: proc {size_set, size_hv, size_axis}
size_x,         size_y          :: size_w,         size_h
size_x_px,      size_y_px       :: size_w_px,      size_h_px
size_x_percent, size_y_percent  :: size_w_percent, size_h_percent
size_x_fill,    size_y_fill     :: size_w_fill,    size_h_fill
width,          height          :: size_w,         size_h
width_px,       height_px       :: size_w_px,      size_h_px
width_percent,  height_percent  :: size_w_percent, size_h_percent
width_fill,     height_fill     :: size_w_fill,    size_h_fill
w,              h               :: size_w,         size_h
w_fill,         h_fill          :: size_w_fill,    size_h_fill

min_size_set          :: proc (v: Sizing_2D,          h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).min = v}
min_size_px           :: proc (v: Vec2i,              h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).min = {v.x, v.y}}
min_size_percent      :: proc (v: Vec2f,              h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).min = {v.x, v.y}}
min_size_hv           :: proc (x, y: Sizing,          h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).min = {x, y}}
min_size_w            :: proc (x: Sizing,             h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).min.x = x}
min_size_w_px         :: proc (x: int,                h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).min.x = x}
min_size_w_percent    :: proc (x: f32,                h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).min.x = x}
min_size_h            :: proc (y: Sizing,             h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).min.y = y}
min_size_h_px         :: proc (y: int,                h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).min.y = y}
min_size_h_percent    :: proc (y: f32,                h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).min.y = y}
min_size_axis         :: proc (axis: Axis, v: Sizing, h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).min[axis] = v}
min_size_axis_px      :: proc (axis: Axis, v: int,    h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).min[axis] = v}
min_size_axis_percent :: proc (axis: Axis, v: f32,    h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).min[axis] = v}
min_size              :: proc {min_size_set, min_size_hv}
min_size_x,         min_size_y          :: min_size_w,         min_size_h
min_size_x_px,      min_size_y_px       :: min_size_w_px,      min_size_h_px
min_size_x_percent, min_size_y_percent  :: min_size_w_percent, min_size_h_percent
min_width,          min_height          :: min_size_w,         min_size_h
min_width_px,       min_height_px       :: min_size_w_px,      min_size_h_px
min_width_percent,  min_height_percent  :: min_size_w_percent, min_size_h_percent
min_w,              min_h               :: min_size_w,         min_size_h

max_size_set          :: proc (v: Sizing_2D,          h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).max = v}
max_size_px           :: proc (v: Vec2i,              h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).max = {v.x, v.y}}
max_size_percent      :: proc (v: Vec2f,              h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).max = {v.x, v.y}}
max_size_fill         :: proc (                       h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).max = FILL}
max_size_hv           :: proc (x, y: Sizing,          h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).max = {x, y}}
max_size_w            :: proc (x: Sizing,             h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).max.x = x}
max_size_w_px         :: proc (x: int,                h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).max.x = x}
max_size_w_percent    :: proc (x: f32,                h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).max.x = x}
max_size_w_fill       :: proc (                       h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).max.x = FILL}
max_size_h            :: proc (y: Sizing,             h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).max.y = y}
max_size_h_px         :: proc (y: int,                h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).max.y = y}
max_size_h_percent    :: proc (y: f32,                h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).max.y = y}
max_size_h_fill       :: proc (                       h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).max.y = FILL}
max_size_axis         :: proc (axis: Axis, v: Sizing, h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).max[axis] = v}
max_size_axis_px      :: proc (axis: Axis, v: int,    h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).max[axis] = v}
max_size_axis_percent :: proc (axis: Axis, v: f32,    h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).max[axis] = v}
max_size_axis_fill    :: proc (axis: Axis,            h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).max[axis] = FILL}
max_size              :: proc {max_size_set, max_size_hv}
max_size_x,         max_size_y          :: max_size_w,         max_size_h
max_size_x_px,      max_size_y_px       :: max_size_w_px,      max_size_h_px
max_size_x_percent, max_size_y_percent  :: max_size_w_percent, max_size_h_percent
max_size_x_fill,    max_size_y_fill     :: max_size_w_fill,    max_size_h_fill
max_width,          max_height          :: max_size_w,         max_size_h
max_width_px,       max_height_px       :: max_size_w_px,      max_size_h_px
max_width_percent,  max_height_percent  :: max_size_w_percent, max_size_h_percent
max_width_fill,     max_height_fill     :: max_size_w_fill,    max_size_h_fill
max_w,              max_h               :: max_size_w,         max_size_h
max_w_fill,         max_h_fill          :: max_size_w_fill,    max_size_h_fill

origin_set  :: proc (v: Sizing_2D,          h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).origin = v}
origin_axis :: proc (axis: Axis, v: Sizing, h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).origin[axis] = v}
origin_left :: proc (v: Sizing,             h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).origin.x = v}
origin_top  :: proc (v: Sizing,             h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).origin.y = v}
origin      :: proc {origin_set, origin_axis}

pos_set   :: proc (v: Sizing_2D,          h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).pos = v}
pos_axis  :: proc (axis: Axis, v: Sizing, h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).pos[axis] = v}
pos_left  :: proc (v: Sizing,             h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).pos.x = v}
pos_top   :: proc (v: Sizing,             h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).pos.y = v}
pos       :: proc {pos_set, pos_axis}
left, top :: pos_left, pos_top
l,    t   :: pos_left, pos_top

center_both :: proc (h: Element_Handle = {}, loc := #caller_location) {
	origin(Sizing_2D{0.5, 0.5}, h, loc)
	pos(Sizing_2D{0.5, 0.5}, h, loc)
}
center_axis :: proc (axis: Axis, h: Element_Handle = {}, loc := #caller_location) {
	origin(axis, 0.5, h, loc)
	pos(axis, 0.5, h, loc)
}
center_x :: proc (h: Element_Handle = {}, loc := #caller_location) {
	origin_left(0.5, h, loc)
	pos_left(0.5, h, loc)
}
center_y :: proc (h: Element_Handle = {}, loc := #caller_location) {
	origin_top(0.5, h, loc)
	pos_top(0.5, h, loc)
}
center_h :: center_x
center_v :: center_y
center   :: proc {center_both, center_axis}

margin_set         :: proc (v: Insets,          h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).margin = v}
margin_directions  :: proc (l, t, r, b: int,    h: Element_Handle = {}, loc := #caller_location) {margin(Insets{l, t, r, b}, h, loc)}
margin_xy          :: proc (x, y: int,          h: Element_Handle = {}, loc := #caller_location) {margin(x, y, x, y, h, loc)}
margin_axis        :: proc (axis: Axis, v: int, h: Element_Handle = {}, loc := #caller_location) {if axis == .V {margin_v(v)} else {margin_h(v)}}
margin_vec         :: proc (v: Vec2i,           h: Element_Handle = {}, loc := #caller_location) {margin(v.x, v.y, v.x, v.y, h, loc)}
margin_all         :: proc (v: int,             h: Element_Handle = {}, loc := #caller_location) {margin(v, v, v, v, h, loc)}
margin_t           :: proc (v: int,             h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).margin.t = v}
margin_b           :: proc (v: int,             h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).margin.b = v}
margin_l           :: proc (v: int,             h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).margin.l = v}
margin_r           :: proc (v: int,             h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).margin.r = v}
margin_h           :: proc (x: int,             h: Element_Handle = {}, loc := #caller_location) {margin_l(x, h, loc); margin_r(x, h, loc)}
margin_v           :: proc (y: int,             h: Element_Handle = {}, loc := #caller_location) {margin_t(y, h, loc); margin_b(y, h, loc)}
margin             :: proc {margin_set, margin_directions, margin_xy, margin_axis, margin_vec, margin_all}
margin_dirs        :: margin_directions
margin_x, margin_y :: margin_h, margin_v
margin_left, margin_top, margin_right, margin_bot :: margin_l, margin_t, margin_r, margin_b
margin_bottom      :: margin_bot
ml, mt, mr, mb     :: margin_l, margin_t, margin_r, margin_b
m                  :: margin

padding_set          :: proc (v: Insets,          h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).padding = v}
padding_directions   :: proc (l, t, r, b: int,    h: Element_Handle = {}, loc := #caller_location) {padding(Insets{l, t, r, b}, h, loc)}
padding_xy           :: proc (x, y: int,          h: Element_Handle = {}, loc := #caller_location) {padding(x, y, x, y, h, loc)}
padding_axis         :: proc (axis: Axis, v: int, h: Element_Handle = {}, loc := #caller_location) {if axis == .V {padding_v(v)} else {padding_h(v)}}
padding_vec          :: proc (v: Vec2i,           h: Element_Handle = {}, loc := #caller_location) {padding(v.x, v.y, v.x, v.y, h, loc)}
padding_all          :: proc (v: int,             h: Element_Handle = {}, loc := #caller_location) {padding(v, v, v, v, h, loc)}
padding_t            :: proc (v: int,             h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).padding.t = v}
padding_b            :: proc (v: int,             h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).padding.b = v}
padding_l            :: proc (v: int,             h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).padding.l = v}
padding_r            :: proc (v: int,             h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).padding.r = v}
padding_h            :: proc (x: int,             h: Element_Handle = {}, loc := #caller_location) {padding_l(x, h, loc); padding_r(x, h, loc)}
padding_v            :: proc (y: int,             h: Element_Handle = {}, loc := #caller_location) {padding_t(y, h, loc); padding_b(y, h, loc)}
padding              :: proc {padding_set, padding_directions, padding_xy, padding_axis, padding_vec, padding_all}
padding_dirs         :: padding_directions
padding_x, padding_y :: padding_h, padding_v
padding_left, padding_top, padding_right, padding_bot :: padding_l, padding_t, padding_r, padding_b
padding_bottom       :: padding_bot
pl, pt, pr, pb       :: padding_l, padding_t, padding_r, padding_b
p                    :: padding


layout_axis :: proc (axis: Axis, cb: proc (), deps: Axis_Set = {}, h: Element_Handle = {}, loc := #caller_location) {
	deps := deps if deps != {} else {axis}
	element_get_or_curr(h, loc).layout[axis] = {cb, deps}
}
layout :: proc {layout_axis}

effect  :: proc (cb: proc (), h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).effect  = cb}
subtree :: proc (cb: proc (), h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).subtree = cb}
cleanup :: proc (cb: proc (), h: Element_Handle = {}, loc := #caller_location) {element_get_or_curr(h, loc).cleanup = cb}
