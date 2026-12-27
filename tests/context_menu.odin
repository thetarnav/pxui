package tests

import "core:testing"

import px ".."

Menu_Fixture :: struct {
	state: px.Context_Menu_State,
	popup, item: px.Element_Handle,
	selected: int,
}

menu_frame :: proc (fixture: ^Menu_Fixture, trigger := true) {
	fixture.popup, fixture.item = {}, {}
	begin_interaction_frame()
	px.context_menu_frame_begin(&fixture.state)
	if trigger {px.panel()
		px.size_px({20, 20})
		px.context_menu(proc (fixture: ^Menu_Fixture) {
			fixture.popup = px.element_curr().handle
			{px.context_menu_item(1)
				px.size_px({25, 12})
				fixture.item = px.element_curr().handle
				if px.is_clicked() {
					fixture.selected += 1
					px.context_menu_close()
				}
			}
		}, fixture)
	}
	px.context_menu_frame_end()
	px.frame_end()
}

menu_click :: proc (at: px.Vec2i, button: px.Mouse_Button) {
	px.pointer_push(px.Pointer_Down{pos=at, button=button})
	px.pointer_push(px.Pointer_Up{pos=at, button=button})
}

@(test)
test_context_menu_dismisses_on_outside_press_or_missing_trigger :: proc (t: ^testing.T) {
	px.init(context.allocator)
	defer px.shutdown()

	fixture: Menu_Fixture
	menu_frame(&fixture)
	menu_click({5, 6}, .Right)
	menu_frame(&fixture)
	testing.expect(t, px.context_menu_is_open(&fixture.state))

	px.pointer_push(px.Pointer_Down{pos={80, 80}, button=.Left})
	menu_frame(&fixture)
	testing.expect(t, !px.context_menu_is_open(&fixture.state))
	testing.expect(t, fixture.popup == {})

	px.pointer_push(px.Pointer_Up{pos={80, 80}, button=.Left})
	menu_click({5, 6}, .Right)
	menu_frame(&fixture)
	testing.expect(t, px.context_menu_is_open(&fixture.state))
	menu_frame(&fixture, trigger=false)
	testing.expect(t, !px.context_menu_is_open(&fixture.state))
	testing.expect(t, fixture.popup == {})
}

@(test)
test_context_menu_opens_on_right_click_and_selects :: proc (t: ^testing.T) {
	px.init(context.allocator)
	defer px.shutdown()

	fixture: Menu_Fixture
	menu_frame(&fixture)
	menu_click({5, 6}, .Left)
	menu_frame(&fixture)
	testing.expect(t, fixture.popup == {})

	menu_click({5, 6}, .Right)
	px.pointer_push(px.Pointer_Move{pos={8, 9}})
	menu_frame(&fixture)
	testing.expect(t, fixture.popup != {})
	if fixture.popup == {} do return
	testing.expect_value(t, px.element_screen_pos(fixture.popup), px.Vec2i{5, 6})

	menu_click({10, 10}, .Left)
	menu_frame(&fixture)
	testing.expect_value(t, fixture.selected, 1)
	testing.expect(t, !px.context_menu_is_open(&fixture.state))
	menu_frame(&fixture)
	testing.expect(t, fixture.popup == {})
}

@(test)
test_context_menu_ignores_open_followed_by_outside_press_in_same_frame :: proc (t: ^testing.T) {
	px.init(context.allocator)
	defer px.shutdown()

	fixture: Menu_Fixture
	menu_frame(&fixture)
	menu_click({5, 6}, .Right)
	px.pointer_push(px.Pointer_Down{pos={80, 80}, button=.Left})
	menu_frame(&fixture)
	testing.expect(t, !px.context_menu_is_open(&fixture.state))
	testing.expect(t, fixture.popup == {})
}

@(test)
test_context_menu_raw_copies_payload_before_building :: proc (t: ^testing.T) {
	px.init(context.allocator)
	defer px.shutdown()

	Payload :: struct {result: ^int, value: int}
	state: px.Context_Menu_State
	result: int
	frame :: proc (state: ^px.Context_Menu_State, result: ^int) {
		begin_interaction_frame()
		px.context_menu_frame_begin(state)
		{px.panel()
			px.size_px({20, 20})
			payload := Payload{result, 42}
			px.context_menu_raw(proc (data: rawptr) {
				p := (^Payload)(data)
				p.result^ = p.value
			}, rawptr(&payload), size_of(Payload), align_of(Payload))
			payload.value = -1
		}
		px.context_menu_frame_end()
		px.frame_end()
	}
	frame(&state, &result)
	testing.expect_value(t, result, 0)
	menu_click({5, 6}, .Right)
	frame(&state, &result)
	testing.expect_value(t, result, 42)
}

@(test)
test_context_menu_keeps_popup_inside_viewport :: proc (t: ^testing.T) {
	px.init(context.allocator)
	defer px.shutdown()

	state: px.Context_Menu_State
	popup, child: px.Element_Handle
	Data :: struct {popup, child: ^px.Element_Handle}
	frame :: proc (state: ^px.Context_Menu_State, data: Data) {
		begin_interaction_frame()
		px.context_menu_frame_begin(state)
		{px.panel()
			px.size_fill()
			px.context_menu(proc (data: Data) {
				data.popup^ = px.element_curr().handle
				{px.context_menu_item()
					px.size_px({25, 12})
					px.context_menu(proc (child: ^px.Element_Handle) {
						child^ = px.element_curr().handle
						px.size_px({30, 20})
					}, data.child)
				}
			}, data)
		}
		px.context_menu_frame_end()
		px.frame_end()
	}
	data := Data{&popup, &child}
	frame(&state, data)
	menu_click({97, 98}, .Right)
	frame(&state, data)
	testing.expect(t, popup != {})
	if popup == {} do return
	testing.expect_value(t, px.element_screen_pos(popup), px.Vec2i{75, 88})
	frame(&state, data)
	testing.expect(t, child != {})
	if child == {} do return
	testing.expect_value(t, px.element_screen_pos(child), px.Vec2i{45, 80})
}

@(test)
test_context_menu_nested_hover_and_selection :: proc (t: ^testing.T) {
	px.init(context.allocator)
	defer px.shutdown()

	Fixture :: struct {
		state: px.Context_Menu_State,
		child, grandchild: px.Element_Handle,
		show_branch: bool,
		branch_hovered: bool,
		selected: int,
	}
	frame :: proc (f: ^Fixture) {
		f.child, f.grandchild = {}, {}
		f.branch_hovered = false
		begin_interaction_frame()
		px.context_menu_frame_begin(&f.state)
		{px.panel()
			px.size_px({20, 20})
			px.context_menu(proc (f: ^Fixture) {
				{px.v_stack(gap=1)
					if f.show_branch {px.context_menu_item(1)
						px.size_px({20, 10})
						f.branch_hovered = px.context_menu_hovered()
						px.context_menu(proc (f: ^Fixture) {
							f.child = px.element_curr().handle
							{px.context_menu_item(2)
								px.size_px({20, 10})
								px.context_menu(proc (f: ^Fixture) {
									f.grandchild = px.element_curr().handle
									{px.context_menu_item(3)
										px.size_px({20, 10})
										if px.is_clicked() {
											f.selected += 1
											px.context_menu_close()
										}
									}
								}, f)
							}
						}, f)
					}
					{px.context_menu_item(4)
						px.size_px({20, 10})
					}
				}
			}, f)
		}
		px.context_menu_frame_end()
		px.frame_end()
	}

	f := Fixture{show_branch=true}
	frame(&f)
	menu_click({5, 6}, .Right)
	px.pointer_push(px.Pointer_Move{pos={40, 40}})
	frame(&f)
	testing.expect(t, f.child == {})

	px.pointer_push(px.Pointer_Move{pos={10, 8}})
	frame(&f)
	testing.expect(t, f.child != {} && f.branch_hovered)
	if f.child == {} do return
	testing.expect_value(t, px.element_screen_pos(f.child), px.Vec2i{25, 6})

	px.pointer_push(px.Pointer_Move{pos={10, 20}})
	frame(&f)
	testing.expect(t, f.child == {} && !f.branch_hovered)

	px.pointer_push(px.Pointer_Move{pos={10, 8}})
	frame(&f)
	px.pointer_push(px.Pointer_Move{pos={30, 8}})
	frame(&f)
	testing.expect(t, f.grandchild != {} && f.branch_hovered)
	if f.grandchild == {} do return
	testing.expect_value(t, px.element_screen_pos(f.grandchild), px.Vec2i{45, 6})

	f.show_branch = false
	frame(&f)
	testing.expect(t, f.child == {} && f.grandchild == {})
	f.show_branch = true
	px.pointer_push(px.Pointer_Move{pos={10, 8}})
	frame(&f)
	frame(&f)
	px.pointer_push(px.Pointer_Move{pos={30, 8}})
	frame(&f)
	menu_click({50, 8}, .Left)
	frame(&f)
	testing.expect(t, f.branch_hovered)
	testing.expect_value(t, f.selected, 1)
	testing.expect(t, !px.context_menu_is_open(&f.state))
}
