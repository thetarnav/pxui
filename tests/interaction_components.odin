package tests

import "core:testing"

import px ".."

interaction_slider_frame :: proc (value: ^f32) {
	begin_interaction_frame()
	{px.slider(value)
		px.size_px({90, 20})

		{px.slider_thumb()
			px.width(10)
		}
	}
	px.frame_end()
}

@(test)
test_slider_thumb_drags_outside_and_uses_release_position :: proc (t: ^testing.T) {
	px.init(context.allocator)
	defer px.shutdown()

	value: f32 = 0.25
	interaction_slider_frame(&value)
	px.pointer_push(px.Pointer_Down{pos={23, 10}, button=.Left})
	interaction_slider_frame(&value)
	testing.expect(t, value == 0.25, "pressing the thumb should not jump")

	px.pointer_push(px.Pointer_Move{pos={63, 70}, delta={40, 60}})
	interaction_slider_frame(&value)
	testing.expect(t, value == 0.75, "captured motion should work outside the slider")

	px.pointer_push(px.Pointer_Up{pos={83, 70}, button=.Left})
	interaction_slider_frame(&value)
	testing.expect(t, value == 1, "release should apply the final position")

	px.pointer_push(px.Pointer_Move{pos={20, 10}, delta={-63, -60}})
	interaction_slider_frame(&value)
	testing.expect(t, value == 1, "motion after release should not change the slider")
}

@(test)
test_slider_applies_multiple_gestures_in_event_order :: proc (t: ^testing.T) {
	px.init(context.allocator)
	defer px.shutdown()

	value: f32 = 0.25
	interaction_slider_frame(&value)
	px.pointer_push(px.Pointer_Down{pos={50, 10}, button=.Left})
	px.pointer_push(px.Pointer_Up{pos={60, 10}, button=.Left})
	px.pointer_push(px.Pointer_Down{pos={70, 10}, button=.Left})
	px.pointer_push(px.Pointer_Move{pos={77, 70}, delta={7, 60}})
	interaction_slider_frame(&value)
	testing.expect(t, value == 0.9, "an earlier release must not terminate the active drag")
}

interaction_scrollbar_frame :: proc (want_dragging: bool, t: ^testing.T) -> (scroll: f32) {
	px.frame_begin()
	px.size_px({80, 40})
	h: px.Element_Handle
	{px.scroll_area(.V)
		h = px.element_curr().handle
		{test_node("content", 1)
			px.size_hv(px.FILL, 80)
		}
		{px.scrollbar(4, 8)
			{px.scrollbar_thumb()
				testing.expect(t, px.scrollbar_is_dragging() == want_dragging, "thumb style should follow capture during build")
				// The example styles the thumb with an interactable inset panel.
				{px.panel()
					px.size_fill()
					px.margin(1)
				}
			}
		}
	}
	px.frame_end()
	return px.scroll_value(h)
}

controlled_scrollbar_frame :: proc (scroll: ^f32, want_dragging: bool, t: ^testing.T) {
	px.frame_begin()
	px.size_px({80, 40})
	{px.scrollbar_controlled(.H, 4, 8, 100, 50, scroll)
		{px.scrollbar_thumb()
			testing.expect(t, px.scrollbar_is_dragging() == want_dragging, "controlled thumb should use built-in capture")
		}
	}
	px.frame_end()
}

@(test)
test_controlled_scrollbar_updates_external_scroll_value :: proc (t: ^testing.T) {
	px.init(context.allocator)
	defer px.shutdown()

	scroll: f32 = -25
	controlled_scrollbar_frame(&scroll, false, t)
	px.pointer_push(px.Pointer_Down{pos={25, 2}, button=.Left})
	controlled_scrollbar_frame(&scroll, true, t)
	px.pointer_push(px.Pointer_Move{pos={40, 2}, delta={15, 0}})
	controlled_scrollbar_frame(&scroll, true, t)
	testing.expect(t, scroll < -40 && scroll > -45, "drag should update the controlled value over the full scroll range")
}

@(test)
test_scrollbar_keeps_capture_outside_until_cancelled :: proc (t: ^testing.T) {
	px.init(context.allocator)
	defer px.shutdown()

	testing.expect(t, interaction_scrollbar_frame(false, t) == 0)
	px.pointer_push(px.Pointer_Down{pos={2, 8}, button=.Left})
	testing.expect(t, interaction_scrollbar_frame(true, t) == 0)

	px.pointer_push(px.Pointer_Move{pos={50, 18}, delta={48, 10}})
	testing.expect(t, interaction_scrollbar_frame(true, t) == -20)

	px.pointer_push(px.Pointer_Cancel{})
	px.pointer_push(px.Pointer_Move{pos={50, 28}, delta={0, 10}})
	px.pointer_push(px.Pointer_Up{pos={50, 28}, button=.Left})
	testing.expect(t, interaction_scrollbar_frame(false, t) == -20)
}

@(test)
test_removing_capture_owner_does_not_transfer_release :: proc (t: ^testing.T) {
	px.init(context.allocator)
	defer px.shutdown()

	parent, child, overlay: px.Element_Handle
	begin_interaction_frame()
	interaction_scene(&parent, &child, &overlay)
	px.frame_end()

	px.pointer_push(px.Pointer_Down{pos={5, 5}, button=.Left})
	begin_interaction_frame()
	interaction_scene(&parent, &child, &overlay)
	testing.expect(t, px.pointer_is_held(.Left, child))
	px.frame_end()

	begin_interaction_frame()
	px.frame_end()
	testing.expect(t, !px.pointer_is_held(.Left, child))
	testing.expect(t, px.pointer_is_cancelled(.Left, child))

	begin_interaction_frame()
	interaction_scene(&parent, &child, &overlay)
	px.frame_end()
	px.pointer_push(px.Pointer_Up{pos={5, 5}, button=.Left})
	begin_interaction_frame()
	interaction_scene(&parent, &child, &overlay)
	testing.expect(t, !px.pointer_is_released(.Left, child))
	testing.expect(t, !px.pointer_is_clicked(.Left, child))
	px.frame_end()
}
