package tests

import "core:testing"

import px ".."

begin_interaction_frame :: proc () {
	px.frame_begin()
	px.size_px({100, 100})
}

interaction_scene :: proc (parent, child, overlay: ^px.Element_Handle, capture_pan := false) {
	{test_node("parent", 1)
		px.size_px({30, 30})
		parent^ = px.element_curr().handle
		if capture_pan do px.pointer_capture_descendants(.Pan)

		{test_node("child", 2)
			px.size_px({20, 20})
			child^ = px.element_curr().handle
		}
	}
	{test_node("overlay", 3)
		px.size_px({30, 30})
		px.pos_set({50, 50})
		overlay^ = px.element_curr().handle
	}
}

@(test)
test_wheel_routes_by_event_position_to_nearest_capture_ancestor :: proc (t: ^testing.T) {
	px.init(context.allocator)
	defer px.shutdown()

	build :: proc () -> (canvas, list: px.Element_Handle) {
		{test_node("canvas", 1)
			px.size_px({100, 100})
			px.captures_wheel()
			canvas = px.element_curr().handle
			{test_node("list", 2)
				px.size_px({30, 30})
				px.captures_wheel()
				list = px.element_curr().handle
				{test_node("row", 3)
					px.size_px({20, 20})
				}
			}
		}
		{test_node("overlay", 4)
			px.pos_set({50, 50})
			px.size_px({25, 25})
		}
		return
	}

	begin_interaction_frame()
	canvas, list := build()
	px.frame_end()

	px.frame_set_input({mouse_pos={5, 5}, mouse_wheel={0, -10}})
	begin_interaction_frame()
	testing.expect(t, px.wheel_delta_in(list) == px.Vec2f{0, -10})
	testing.expect(t, !px.is_wheel_in(canvas))
	_, _ = build()
	px.frame_end()

	px.frame_set_input({})
	px.pointer_push(px.Pointer_Wheel{pos={5, 5}, delta={0, -20}})
	px.pointer_push(px.Pointer_Wheel{pos={60, 60}, delta={0, -100}})
	px.pointer_push(px.Pointer_Wheel{pos={85, 85}, delta={0, 40}})
	begin_interaction_frame()
	testing.expect(t, px.wheel_delta_in(list) == px.Vec2f{0, -20})
	testing.expect(t, px.wheel_delta_in(canvas) == px.Vec2f{0, 40})
	testing.expect(t, len(px.pointer_events()) == 2)
	testing.expect(t, px.pointer_capture_owner() == {})
	_, _ = build()
	px.frame_end()

	begin_interaction_frame()
	testing.expect(t, px.wheel_delta_in(list) == px.Vec2f{})
	_, _ = build()
	px.frame_end()
}

@(test)
test_pointer_down_uses_topmost_deepest_target :: proc (t: ^testing.T) {
	px.init(context.allocator)
	defer px.shutdown()

	parent, child, overlay: px.Element_Handle
	begin_interaction_frame()
	interaction_scene(&parent, &child, &overlay)
	px.frame_end()

	px.pointer_push(px.Pointer_Down{pos={5, 5}, button=.Left})
	begin_interaction_frame()
	interaction_scene(&parent, &child, &overlay)

	testing.expect(t, px.is_pressed(.Left, child))
	testing.expect(t, !px.is_clicked(.Left, child))
	testing.expect(t, !px.is_click_in(.Left, parent))
	testing.expect(t, px.pointer_press_pos(.Left, child) == px.Vec2i{5, 5})
	testing.expect(t, !px.pointer_is_pressed(.Left, overlay))
	testing.expect(t, !px.pointer_is_pressed(.Left, parent))
	px.frame_end()
}

@(test)
test_pointer_capture_is_not_hover_target :: proc (t: ^testing.T) {
	px.init(context.allocator)
	defer px.shutdown()

	parent, child, overlay: px.Element_Handle
	begin_interaction_frame()
	interaction_scene(&parent, &child, &overlay)
	px.frame_end()

	px.pointer_push(px.Pointer_Down{pos={5, 5}, button=.Left})
	px.pointer_push(px.Pointer_Move{pos={50, 50}, delta={45, 45}})
	begin_interaction_frame()
	interaction_scene(&parent, &child, &overlay)

	testing.expect(t, px.pointer_is_held(.Left, child))
	testing.expect(t, !px.pointer_is_pressed(.Left, overlay))
	testing.expect(t, !px.pointer_is_held(.Left, overlay))
	testing.expect(t, px.pointer_delta(h=child) == px.Vec2f{45, 45})
	px.frame_end()
	testing.expect(t, px.is_hovered(overlay))
}

@(test)
test_pointer_release_outside_does_not_click :: proc (t: ^testing.T) {
	px.init(context.allocator)
	defer px.shutdown()

	parent, child, overlay: px.Element_Handle
	begin_interaction_frame()
	interaction_scene(&parent, &child, &overlay)
	px.frame_end()

	px.pointer_push(px.Pointer_Down{pos={5, 5}, button=.Left})
	begin_interaction_frame()
	interaction_scene(&parent, &child, &overlay)
	px.frame_end()

	px.pointer_push(px.Pointer_Move{pos={50, 50}, delta={45, 45}})
	px.pointer_push(px.Pointer_Up{pos={50, 50}, button=.Left})
	begin_interaction_frame()
	interaction_scene(&parent, &child, &overlay)

	testing.expect(t, px.pointer_is_released(.Left, child))
	testing.expect(t, !px.is_clicked(.Left, child))
	testing.expect(t, !px.pointer_is_clicked(.Left, parent))
	testing.expect(t, px.pointer_release_pos(.Left, child) == px.Vec2i{50, 50})
	px.frame_end()
}

@(test)
test_pointer_cancel_clears_held_without_click :: proc (t: ^testing.T) {
	px.init(context.allocator)
	defer px.shutdown()

	parent, child, overlay: px.Element_Handle
	begin_interaction_frame()
	interaction_scene(&parent, &child, &overlay)
	px.frame_end()

	px.pointer_push(px.Pointer_Down{pos={5, 5}, button=.Left})
	begin_interaction_frame()
	interaction_scene(&parent, &child, &overlay)
	px.frame_end()

	px.pointer_push(px.Pointer_Cancel{})
	begin_interaction_frame()
	interaction_scene(&parent, &child, &overlay)

	testing.expect(t, px.pointer_is_cancelled(.Left, child))
	testing.expect(t, !px.pointer_is_held(.Left, child))
	testing.expect(t, !px.is_clicked(.Left, child))
	px.frame_end()
}

@(test)
test_pointer_down_and_up_in_one_frame_clicks :: proc (t: ^testing.T) {
	px.init(context.allocator)
	defer px.shutdown()

	parent, child, overlay: px.Element_Handle
	begin_interaction_frame()
	interaction_scene(&parent, &child, &overlay)
	px.frame_end()

	px.pointer_push(px.Pointer_Down{pos={5, 5}, button=.Left})
	px.pointer_push(px.Pointer_Up{pos={5, 5}, button=.Left})
	px.pointer_push(px.Pointer_Down{pos={5, 5}, button=.Left})
	px.pointer_push(px.Pointer_Up{pos={5, 5}, button=.Left})
	begin_interaction_frame()
	interaction_scene(&parent, &child, &overlay)

	testing.expect(t, px.pointer_is_pressed(.Left, child))
	testing.expect(t, px.pointer_is_released(.Left, child))
	testing.expect(t, px.is_clicked(.Left, child))
	testing.expect(t, px.is_click_in(.Left, parent))
	testing.expect(t, !px.pointer_is_held(.Left, child))
	deliveries := px.pointer_events()
	testing.expect(t, len(deliveries) == 4)
	if len(deliveries) == 4 {
		_, first_is_down := deliveries[0].event.(px.Pointer_Down)
		_, first_is_up := deliveries[1].event.(px.Pointer_Up)
		_, second_is_down := deliveries[2].event.(px.Pointer_Down)
		_, second_is_up := deliveries[3].event.(px.Pointer_Up)
		testing.expect(t, deliveries[0].target == child && first_is_down)
		testing.expect(t, deliveries[1].target == child && deliveries[1].clicked && first_is_up)
		testing.expect(t, second_is_down)
		testing.expect(t, deliveries[3].target == child && deliveries[3].clicked && second_is_up)
	}
	px.frame_end()
}

@(test)
test_snapshot_click_uses_original_button_until_release :: proc (t: ^testing.T) {
	px.init(context.allocator)
	defer px.shutdown()

	parent, child, overlay: px.Element_Handle
	begin_interaction_frame()
	interaction_scene(&parent, &child, &overlay)
	px.frame_end()

	px.frame_set_input({mouse_pos={5, 5}, mouse_down={.Left}})
	begin_interaction_frame()
	interaction_scene(&parent, &child, &overlay)
	testing.expect(t, px.is_pressed(.Left, child))
	testing.expect(t, !px.is_clicked(.Left, child))
	px.frame_end()

	px.frame_set_input({mouse_pos={50, 50}, mouse_down={.Left}})
	begin_interaction_frame()
	interaction_scene(&parent, &child, &overlay)
	testing.expect(t, px.pointer_is_held(.Left, child))
	px.frame_end()

	px.frame_set_input({mouse_pos={5, 5}})
	begin_interaction_frame()
	interaction_scene(&parent, &child, &overlay)
	testing.expect(t, px.is_clicked(.Left, child))
	testing.expect(t, !px.is_clicked(.Left, overlay))
	testing.expect(t, !px.is_pressed(.Left, child))
	px.frame_end()

	begin_interaction_frame()
	interaction_scene(&parent, &child, &overlay)
	testing.expect(t, !px.is_clicked(.Left, child))
	px.frame_end()
}

@(test)
test_public_button_capture_cancels_when_owner_is_disabled :: proc (t: ^testing.T) {
	px.init(context.allocator)
	defer px.shutdown()

	build_control :: proc (disabled: bool) -> (owner, child: px.Element_Handle) {
		{test_node("owner", 1)
			px.size_px({30, 30})
			px.pointer_capture_button(.Left)
			if disabled do px.non_interactable()
			owner = px.element_curr().handle
			{test_node("decoration", 2)
				px.size_px({20, 20})
				child = px.element_curr().handle
			}
		}
		return
	}

	begin_interaction_frame()
	owner, child := build_control(false)
	px.frame_end()

	px.pointer_push(px.Pointer_Down{pos={5, 5}, button=.Left})
	begin_interaction_frame()
	_, _ = build_control(true)
	testing.expect(t, px.pointer_capture_owner() == owner)
	testing.expect(t, px.is_pressed(.Left, owner))
	testing.expect(t, !px.is_pressed(.Left, child))
	px.frame_end()

	px.pointer_push(px.Pointer_Up{pos={5, 5}, button=.Left})
	begin_interaction_frame()
	_, _ = build_control(false)
	testing.expect(t, px.pointer_capture_owner() == {})
	testing.expect(t, px.pointer_is_cancelled(.Left, owner))
	testing.expect(t, !px.is_released(.Left, owner))
	testing.expect(t, !px.is_clicked(.Left, child))
	px.frame_end()
}

@(test)
test_pan_modifier_captures_at_ancestor_without_clicking_it :: proc (t: ^testing.T) {
	px.init(context.allocator)
	defer px.shutdown()

	parent, child, overlay: px.Element_Handle
	begin_interaction_frame()
	interaction_scene(&parent, &child, &overlay, capture_pan=true)
	px.frame_end()

	px.pointer_push(px.Pointer_Down{pos={5, 5}, button=.Left, modifiers={.Pan}})
	begin_interaction_frame()
	interaction_scene(&parent, &child, &overlay, capture_pan=true)

	testing.expect(t, px.pointer_is_pressed(.Left, parent))
	testing.expect(t, !px.pointer_is_pressed(.Left, child))
	px.frame_end()

	// Release over the parent itself, not the child where the press began.
	px.pointer_push(px.Pointer_Up{pos={25, 25}, button=.Left})
	begin_interaction_frame()
	interaction_scene(&parent, &child, &overlay, capture_pan=true)

	testing.expect(t, px.pointer_is_released(.Left, parent))
	testing.expect(t, !px.pointer_is_clicked(.Left, parent))
	testing.expect(t, !px.is_clicked(.Left, child))
	px.frame_end()
}
