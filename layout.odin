package pxui

import "core:math"
import "core:slice"


@private
_stack_update_layout :: proc (el: ^Element, $AX: Axis, gap: int = 0) {

	child_id: Element_Handle
	prev, has_children := each_element_layout_child(el, &child_id)
	if !has_children do return

	cursor := element_bounds(prev, AX) + gap

	for child in each_element_layout_child(el, &child_id) {
		defer prev = child

		// Each child's bounds follow the previous child's bounds, with a gap
		element_set_pos(child, AX, cursor)
		cursor += element_bounds(child, AX) + gap
	}

	// Total size includes the last child's bounds (without the trailing gap).
	element_set_inner_bounds(el, AX, cursor - gap)
}

Stack :: struct {axis: Axis, gap: int}
stack_update_layout :: proc () {
	el := element_curr()
	s  := element_state(Stack, el)
	if s.axis == .X do _stack_update_layout(el, .X, s.gap)
	else            do _stack_update_layout(el, .Y, s.gap)
}
stack_begin :: proc (axis: Axis = .V, gap: int = 0, #any_int id: u64 = 0, loc := #caller_location) {
	s := element_push(Stack, id, loc)
	s^ = {axis, gap}
	layout(axis, stack_update_layout)
}
stack_end :: proc (axis: Axis = .V, gap: int = 0, #any_int id: u64 = 0, loc := #caller_location) {
	assert(element_matches(Stack, id, loc=loc), loc=loc)
	element_pop()
}
@(deferred_in=stack_end)
stack :: proc (axis: Axis = .V, gap: int = 0, #any_int id: u64 = 0, loc := #caller_location) -> bool {
	stack_begin(axis, gap, id, loc)
	return true
}

v_stack_begin :: proc (gap: int = 0, #any_int id: u64 = 0, loc := #caller_location) {
	stack_begin(.V, gap, id, loc)
}
v_stack_end :: proc (gap: int = 0, #any_int id: u64 = 0, loc := #caller_location) {
	stack_end(.V, gap, id, loc)
}
@(deferred_in=v_stack_end)
v_stack :: proc (gap: int = 0, #any_int id: u64 = 0, loc := #caller_location) -> bool {
	v_stack_begin(gap, id, loc)
	return true
}

h_stack_begin :: proc (gap: int = 0, #any_int id: u64 = 0, loc := #caller_location) {
	stack_begin(.H, gap, id, loc)
}
h_stack_end :: proc (gap: int = 0, #any_int id: u64 = 0, loc := #caller_location) {
	stack_end(.H, gap, id, loc)
}
@(deferred_in=h_stack_end)
h_stack :: proc (gap: int = 0, #any_int id: u64 = 0, loc := #caller_location) -> bool {
	h_stack_begin(gap, id, loc)
	return true
}


@private
_flex_update_layout :: proc (el: ^Element, $AXIS: Axis, gap: Vec2i = 0) {

	child_id: Element_Handle
	prev, has_children := each_element_layout_child(el, &child_id)
	if !has_children do return

	PERP :: Axis((int(AXIS) + 1) % 2)

	// Wrapping can use the available space even when the box is content-sized.
	max_size := element_inner_available_bounds(el, AXIS)

	// Position first child at the start of the reference plane.
	element_set_pos(prev, {0, 0})
	cursor: Vec2i
	cursor[PERP] = 0
	cursor[AXIS] = element_bounds(prev, AXIS) + gap[AXIS]
	row_perp := element_bounds(prev, PERP)
	max_row_axis := row_perp

	for child in each_element_layout_child(el, &child_id) {
		defer prev = child

		child_axis := element_bounds(child, AXIS)
		child_perp := element_bounds(child, PERP)

		// Wrap to a new row if the next child doesn't fit.
		// Leave room for the gap between this child and
		// the next on the same row.
		if cursor[AXIS] > 0 &&
		   cursor[AXIS] + child_axis + gap[AXIS] > max_size
		{
			cursor[AXIS] = 0
			cursor[PERP] += row_perp + gap[PERP]
			row_perp = 0
		}

		element_set_pos(child, cursor)

		max_row_axis  = max(max_row_axis, cursor[AXIS] + child_axis)
		cursor[AXIS] += child_axis + gap[AXIS]
		row_perp      = max(row_perp, child_perp)
	}

	element_set_inner_bounds(el, PERP, cursor[PERP] + element_bounds(prev, PERP))
	element_set_inner_bounds(el, AXIS, max_row_axis)
}

Flex :: struct {axis: Axis, gap: Vec2i}
flex_update_layout :: proc () {
	el := element_curr()
	s  := element_state(Flex, el)
	if s.axis == .H do _flex_update_layout(el, .H, s.gap)
	else            do _flex_update_layout(el, .V, s.gap)
}
flex_begin :: proc (axis: Axis = .H, gap: Vec2i = 0, #any_int id: u64 = 0, loc := #caller_location) {
	s := element_push(Flex, id, loc)
	s.axis = axis
	s.gap  = gap
	layout(perp(axis), flex_update_layout, deps={axis, perp(axis)})
}
flex_end :: proc () {
	assert(element_matches(Flex))
	element_pop()
}
@(deferred_none=flex_end)
flex :: proc (axis: Axis = .H, gap: Vec2i = 0, #any_int id: u64 = 0, loc := #caller_location) -> bool {
	flex_begin(axis, gap, id, loc)
	return true
}
@(deferred_none=flex_end)
flex_h :: proc (gap: Vec2i = 0, #any_int id: u64 = 0, loc := #caller_location) -> bool {
	flex_begin(.H, gap, id, loc)
	return true
}
@(deferred_none=flex_end)
flex_v :: proc (gap: Vec2i = 0, #any_int id: u64 = 0, loc := #caller_location) -> bool {
	flex_begin(.V, gap, id, loc)
	return true
}


rect_cut_update_layout :: proc () {

	el  := element_curr()
	s   := element_state(Rect_Cut, el)
	ax  := s.axis
	gap := s.gap

	// space_taken = total outer bounds of non-Fill children.
	space_taken: int
	fills: int

	child_id: Element_Handle
	for child in each_element_layout_child(el, &child_id) {

		if _, is_fill := element_size_rule(ax, child).(Fill); is_fill {
			fills += 1
		} else {
			space_taken += element_bounds(child, ax)
		}

		space_taken += gap
	}

	space_taken = max(space_taken - gap, 0) // Remove last el gap

	prev: ^Element
	child_id = {}
	for child in each_element_layout_child(el, &child_id) {
		defer prev = child

		// All fill-children divide the remaining space equally.
		if _, is_fill := element_size_rule(ax, child).(Fill); is_fill {
			space := (element_inner_bounds(el, ax) - space_taken) / fills
			space_taken += space
			fills -= 1
			element_set_bounds(child, ax, space)
		}

		pos := 0
		if prev != nil {
			pos += element_pos(prev, ax)
			pos += element_bounds(prev, ax)
			pos += gap
		}
		element_set_pos(child, ax, pos)
	}
}

Rect_Cut :: struct {axis: Axis, gap: int}
rect_cut_begin :: proc (axis: Axis = .H, gap: int = 0, #any_int id: u64 = 0, loc := #caller_location) {
	s := element_push(Rect_Cut, id, loc)
	s.axis = axis
	s.gap  = gap
	layout_axis(axis, rect_cut_update_layout)
}
rect_cut_end :: proc (axis: Axis = .H, gap: int = 0, #any_int id: u64 = 0, loc := #caller_location) {
	assert(element_matches(Rect_Cut, id, loc=loc), loc=loc)
	element_pop()
}
@(deferred_in=rect_cut_end)
rect_cut :: proc (axis: Axis = .H, gap: int = 0, #any_int id: u64 = 0, loc := #caller_location) -> bool {
	rect_cut_begin(axis, gap, id, loc)
	return true
}


@private
_masonry_layout_axis :: proc (el: ^Element, c: int, gap: Vec2i, $AXIS: Axis) {

	if !element_has_layout_children(el) do return

	c := c if c > 0 else 1

	PERP :: Axis((int(AXIS) + 1) % 2)

	cols := make([]int, c, context.temp_allocator)

	// TODO: what to do about the flored pixel fraction (it grows space after)
	max_w := element_inner_bounds(el, PERP)
	col_w := (max_w - gap[PERP] * (c-1)) / c

	child_id: Element_Handle
	for child in each_element_layout_child(el, &child_id) {

		min_idx := slice.min_index(cols) or_break

		element_set_pos(child, {AXIS=cols[min_idx], PERP=min_idx * (col_w + gap[PERP])})

		cols[min_idx] += element_bounds(child, AXIS) + gap[AXIS]
	}

	element_set_inner_bounds(el, AXIS, slice.max(cols) - gap[AXIS])
}
@private
_masonry_layout_perp :: proc (el: ^Element, c: int, gap: Vec2i, $AXIS: Axis) {

	if !element_has_layout_children(el) do return

	c := c if c > 0 else 1

	PERP :: Axis((int(AXIS) + 1) % 2)

	max_w := element_inner_bounds(el, PERP)
	col_w := (max_w - gap[PERP] * (c-1)) / c

	child_id: Element_Handle
	for child in each_element_layout_child(el, &child_id) {

		element_set_bounds(child, PERP, col_w)
	}
}

Masonry :: struct {axis: Axis, cols: int, gap: Vec2i}
masonry_begin :: proc (cols: int, axis: Axis = .V, gap: Vec2i = 0, #any_int id: u64 = 0, loc := #caller_location) {
	bounds_check_axis(axis, loc)

	s := element_push(Masonry, id, loc)
	s.axis = axis
	s.cols = cols
	s.gap  = gap

	layout(axis, proc () {
		el := element_curr()
		s  := element_state(Masonry, el)
		if s.axis == .H do _masonry_layout_axis(el, s.cols, s.gap, .H)
		else            do _masonry_layout_axis(el, s.cols, s.gap, .V)
	}, deps={perp(axis)})

	layout(perp(axis), proc () {
		el := element_curr()
		s  := element_state(Masonry, el)
		if s.axis == .H do _masonry_layout_perp(el, s.cols, s.gap, .H)
		else            do _masonry_layout_perp(el, s.cols, s.gap, .V)
	})
}
masonry_end :: proc (cols: int, axis: Axis = .V, gap: Vec2i = 0, #any_int id: u64 = 0, loc := #caller_location) {
	assert(element_matches(Masonry, id, loc=loc), loc=loc)
	element_pop()
}
@(deferred_in=masonry_end)
masonry :: proc (cols: int, axis: Axis = .V, gap: Vec2i = 0, #any_int id: u64 = 0, loc := #caller_location) -> bool {
	masonry_begin(cols, axis, gap, id, loc)
	return true
}


Scroll_Area_Container :: struct {axis: Axis, scroll: f32}
Scroll_Area_Content   :: struct {}
scroll_area_begin :: proc (axis: Axis = .V, #any_int id: u64 = 0, loc := #caller_location) {

	s := element_push(Scroll_Area_Container, id, loc)
	s.axis = axis

	size_fill()
	clip_outside()
	flag(.Capture_Wheel)

	s.scroll += wheel_delta_in_axis(axis)

	layout_axis(axis, proc () {
		area := element_curr()
		s    := element_state(Scroll_Area_Container,)
		ax   := s.axis

		content, ok := element_first_child(area)
		if !ok do return

		oh := element_inner_bounds(area, ax)
		ih := element_bounds(content, ax)

		s.scroll = clamp(s.scroll, -f32(ih-oh), 0)

		element_set_pos(content, ax, int(s.scroll))
	}, deps={axis, perp(axis)})
}
scroll_area_end :: proc (axis: Axis = .V, #any_int id: u64 = 0, loc := #caller_location) {
	assert(element_matches(Scroll_Area_Container, id, loc=loc), loc=loc)
	element_pop()
}
@(deferred_in=scroll_area_end)
scroll_area :: proc (axis: Axis = .V, #any_int id: u64 = 0, loc := #caller_location) -> bool {
	scroll_area_begin(axis, id, loc)
	return true
}

scroll_value :: proc (h: Element_Handle = {}, loc := #caller_location) -> f32 {
	s := element_state(Scroll_Area_Container, h, loc)
	return s.scroll
}

Scroll_Area_Scrollbar       :: struct {drag_offset: f32, size, min_thumb_size: int, controlled: bool, axis: Axis, total, viewport: int, scroll: ^f32}
Scroll_Area_Scrollbar_Thumb :: struct {}
get_thumb_pos_and_size :: proc (oh, ih: int, scroll: f32, min_thumb_size: int) -> (pos, size: int) {
	if ih <= oh || oh <= 0 do return 0, oh
	size = clamp(int(f32(oh)*f32(oh)/f32(ih)), min(min_thumb_size, oh), oh)
	pos = int(math.ceil(math.remap_clamped(-scroll, 0, f32(ih-oh), 0, f32(oh-size))))
	return
}

@(private)
get_controlled_thumb_pos_and_size :: proc (track, total, viewport: int, scroll: f32, min_thumb_size: int) -> (pos, size: int) {
	if total <= viewport || track <= 0 do return 0, track
	size = clamp(int(f32(track)*f32(viewport)/f32(total)), min(min_thumb_size, track), track)
	pos = int(math.ceil(math.remap_clamped(-scroll, 0, f32(total-viewport), 0, f32(track-size))))
	return
}

scrollbar_begin_impl :: proc (axis: Axis, size, min_thumb_size: int, controlled: bool, total, viewport: int, external_scroll: ^f32, loc: Source_Code_Location) {
	s := element_push(Scroll_Area_Scrollbar, loc=loc)
	s.size, s.min_thumb_size = size, min_thumb_size
	s.controlled, s.axis = controlled, axis
	s.total, s.viewport, s.scroll = total, viewport, external_scroll
	pointer_capture_button(.Left)
	position_absolute()
	size_axis_fill(axis)
	size_axis(perp(axis), size)

	layout_axis(axis, proc () {
		scrollbar := element_curr()
		thumb, _  := element_find_child_assert(Scroll_Area_Scrollbar_Thumb, scrollbar)

		using s_scrollbar := element_state(Scroll_Area_Scrollbar, scrollbar)
		scroll_axis := s_scrollbar.axis
		ih, oh := s_scrollbar.total, s_scrollbar.viewport
		current_scroll: f32 = s_scrollbar.scroll^ if s_scrollbar.controlled else 0
		thumb_pos, thumb_size: int
		if s_scrollbar.controlled {
			track := element_bounds(scrollbar, scroll_axis)
			thumb_pos, thumb_size = get_controlled_thumb_pos_and_size(track, ih, oh, current_scroll, min_thumb_size)
		} else {
			container := element_parent(scrollbar)
			s_container := element_state(Scroll_Area_Container, container)
			content, ok := element_first_child(container)
			if !ok do return
			ih = element_bounds(content, scroll_axis)
			oh = element_inner_bounds(container, scroll_axis)
			current_scroll = s_container.scroll
			thumb_pos, thumb_size = get_thumb_pos_and_size(oh, ih, current_scroll, s_scrollbar.min_thumb_size)
		}

		element_set_pos(thumb, scroll_axis, thumb_pos)
		element_set_bounds(thumb, scroll_axis, thumb_size)
	})

	effect(proc () {
		scrollbar := element_curr()
		thumb, _  := element_find_child_assert(Scroll_Area_Scrollbar_Thumb, scrollbar)
		using s_scrollbar := element_state(Scroll_Area_Scrollbar, scrollbar)
		scroll_axis := s_scrollbar.axis
		ih, oh := s_scrollbar.total, s_scrollbar.viewport
		current_scroll: f32 = s_scrollbar.scroll^ if s_scrollbar.controlled else 0
		thumb_pos, thumb_size: int
		track: int
		if s_scrollbar.controlled {
			track = element_bounds(scrollbar, scroll_axis)
			thumb_pos, thumb_size = get_controlled_thumb_pos_and_size(track, ih, oh, current_scroll, min_thumb_size)
		} else {
			container := element_parent(scrollbar)
			s_container := element_state(Scroll_Area_Container, container)
			content, ok := element_first_child(container)
			if !ok do return
			ih = element_bounds(content, scroll_axis)
			track = element_inner_bounds(container, scroll_axis)
			oh = track
			current_scroll = s_container.scroll
			thumb_pos, thumb_size = get_thumb_pos_and_size(track, ih, current_scroll, min_thumb_size)
		}
		track_start := f32(element_screen_pos(scrollbar)[scroll_axis])
		travel := track - thumb_size
		if travel <= 0 do return

		for delivery in pointer_events() {
			if delivery.button != .Left do continue
			if delivery.target != scrollbar.handle && delivery.target != thumb.handle do continue

			pointer: f32
			switch e in delivery.event {
			case Pointer_Down:
				pointer = f32(e.pos[scroll_axis])
				if delivery.target == thumb.handle {
					drag_offset = pointer - track_start - f32(thumb_pos)
					continue
				}
				drag_offset = f32(thumb_size)/2
			case Pointer_Move: pointer = f32(e.pos[scroll_axis])
			case Pointer_Up: pointer = f32(e.pos[scroll_axis])
			case Pointer_Cancel, Pointer_Wheel: continue
			}
			next_scroll := -math.remap_clamped(pointer-track_start-drag_offset, 0, f32(travel), 0, f32(ih-oh))
			if s_scrollbar.controlled {
				s_scrollbar.scroll^ = next_scroll
			} else {
				container := element_parent(scrollbar)
				element_state(Scroll_Area_Container, container).scroll = next_scroll
			}
		}
	})
}

scrollbar_begin :: proc (size, min_thumb_size: int, loc := #caller_location) {
	container := element_state(Scroll_Area_Container, element_curr(), loc)
	scrollbar_begin_impl(container.axis, size, min_thumb_size, false, 0, 0, nil, loc)
}

// `total` and `viewport` use the caller's units; the track itself uses UI pixels.
// `scroll` runs from 0 to -max(total-viewport, 0). Keep it live through frame_end,
// when the layout reads it and the scrollbar effect writes drag updates.
scrollbar_controlled_begin :: proc (axis: Axis, size, min_thumb_size, total, viewport: int, scroll: ^f32, loc := #caller_location) {
	assert(scroll != nil, "controlled scrollbar needs a scroll value")
	scrollbar_begin_impl(axis, size, min_thumb_size, true, total, viewport, scroll, loc)
}
scrollbar_controlled_end :: proc (axis: Axis, size, min_thumb_size, total, viewport: int, scroll: ^f32, loc := #caller_location) {
	assert(element_matches(Scroll_Area_Scrollbar, loc=loc), loc=loc)
	element_pop()
}
@(deferred_in=scrollbar_controlled_end)
scrollbar_controlled :: proc (axis: Axis, size, min_thumb_size, total, viewport: int, scroll: ^f32, loc := #caller_location) -> bool {
	scrollbar_controlled_begin(axis, size, min_thumb_size, total, viewport, scroll, loc)
	return true
}

scrollbar_end :: proc (size, min_thumb_size: int, loc := #caller_location) {
	assert(element_matches(Scroll_Area_Scrollbar, loc=loc), loc=loc)
	element_pop()
}
@(deferred_in=scrollbar_end)
scrollbar :: proc (size, min_thumb_size: int, loc := #caller_location) -> bool {
	scrollbar_begin(size, min_thumb_size, loc)
	return true
}

scrollbar_thumb_begin :: proc (loc := #caller_location) {
	element_push(Scroll_Area_Scrollbar_Thumb, loc=loc)
	pointer_capture_button(.Left)
	size_fill()
}
scrollbar_thumb_end :: proc (loc := #caller_location) {
	assert(element_matches(Scroll_Area_Scrollbar_Thumb, loc=loc), loc=loc)
	element_pop()
}
@(deferred_in=scrollbar_thumb_end)
scrollbar_thumb :: proc (loc := #caller_location) -> bool {
	scrollbar_thumb_begin(loc)
	return true
}

scrollbar_is_dragging :: proc (loc := #caller_location) -> bool {
	scrollbar := element_parent(loc=loc) if element_matches(Scroll_Area_Scrollbar_Thumb, loc=loc) else element_curr(loc=loc)
	assert(element_matches(Scroll_Area_Scrollbar, h=scrollbar, loc=loc), loc=loc)
	owner := pointer_capture_owner(.Left)
	if owner == scrollbar.handle do return true
	if owner == {} || !element_matches(Scroll_Area_Scrollbar_Thumb, h=owner, loc=loc) do return false
	return element_parent(owner, loc=loc) == scrollbar
}
