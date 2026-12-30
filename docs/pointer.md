# Pointer input and capture

PxUI separates **hover**, **capture**, and **click**. Hover follows the pointer. Capture belongs to one element per mouse button and lasts from down to up or cancellation. A click is a release over the same element that was directly hit on down. A drag can therefore leave its control without losing updates, while releasing over a different control cannot activate either one.

## Host input and frame timing

The host supplies time through `frame_set_input(Frame_Input)` before `frame_begin`. There are two ways to supply the pointer:

| Mode | Host provides | What PxUI can recover |
| --- | --- | --- |
| Snapshot (the Karl2D example) | `mouse_pos`, the current `mouse_down` set, and `mouse_wheel` in `Frame_Input` | One inferred transition per button per frame, at the sampled position. Capture still persists across frames. |
| Ordered (Origami) | Calls to `pointer_push` between frames | Every down, move, up, wheel, and cancellation in order, at the coordinates carried by each event. |

Suppose a button is up at frame A, then the user presses and releases it before frame B. The snapshot is `up → up`, identical to doing nothing. In ordered mode, `Down(A)` and `Up(A)` at the same element both arrive in frame B, so the component sees a press, a release, and a click. A second example: if a down happens over a thumb and the pointer moves outside before the frame, ordered input captures the thumb first; a snapshot can only infer a down at the later, outside position.

In ordered mode, the first `pointer_push` opts the context into events until shutdown. Do not mix in button or wheel snapshots after that. Initialize and lay out at least one frame before expecting events to hit an element. `Pointer_Down` carries position, button, and the host's modifier set at that instant; `Pointer_Up` carries position and button. `Pointer_Move` carries absolute position and relative delta. Convert both to PxUI layout coordinates before submitting them. Send `Pointer_Cancel{}` when the window loses focus; the backend still has to deliver OS motion and button-up outside the window if that behavior is wanted. PxUI capture is not OS mouse capture. `Pointer_Wheel` carries the position at the time of scrolling and a delta in UI pixels. Snapshot hosts instead supply one aggregate wheel delta at the sampled `mouse_pos`.

Routing at `frame_begin` uses the last completed layout, before frame-local state is cleared for rebuilding. Therefore a down targets what the user saw, not whatever new geometry a component generates in reaction to it. Hover is updated separately after the new layout. When an element disappears, the normal element cleanup pass cancels any held capture (including an element kept alive for exit animation). If a previously captured element is no longer interactable, the next `frame_begin` cancels it before processing more input. Cancellation is not a release or a click.

## How a target is chosen

1. Hit-test at the event position. Within a hit parent, visit children in reverse sibling order and descend into the first interactable child whose box contains the point. An overlapping sibling outside that subtree is not eligible to intercept its input.
2. If the hit element or an ancestor declared a matching `pointer_capture_descendants` modifier, the closest such declaration wins. Otherwise, the closest `pointer_capture_button` declaration for that button wins. With no override, the deepest hit element owns the press.
3. Deliver moves and up to that owner regardless of hover or later modifier changes. An up clicks only if the initial direct hit was the owner **and** the current direct hit is still that owner. Redirecting a child press to an ancestor does not turn it into an ancestor click.

For example, a scrollbar thumb can declare `pointer_capture_button(.Left)` so a styling panel inside it cannot steal the drag. The scrollbar uses ownership rather than hover to pick its grabbed style. Origami declares `pointer_capture_descendants(.Pan)` on the canvas so a Space-modified press can pan over a node without the node receiving it. PxUI only sees `.Pan`; the host decides that Space means pan.

## Wheel routing

Wheel events do not acquire a button capture or use an existing one. For each event, PxUI hit-tests at its position, then walks from the hit element toward the root. The first element that declared `captures_wheel()` receives the entire event; without one, the event is discarded. An overlapping sibling blocks elements behind it even if the sibling has no wheel handler. This lets a scroll area take precedence over a canvas while leaving the canvas free to zoom where it is the target.

Use `is_wheel_in` to check for a delivery and `wheel_delta_in` (or its axis helpers) to sum the delivered deltas. Read `Pointer_Wheel` deliveries from `pointer_events()` when you need each event's position or order. The delivery's `button` field does not apply to wheel events.

## Public procedures

Unless stated otherwise, button arguments default to `.Left` and an omitted element handle means the current element. Declare capture rules while building the element, so they are available when the next frame processes input.

| Procedure | What it does |
| --- | --- |
| `frame_set_input` | Sets the frame snapshot before `frame_begin`. In ordered mode, the router supplies pointer fields; time still comes from the snapshot. |
| `pointer_push` | Appends one normalized event to the queue. It does not dispatch immediately. |
| `pointer_capture_button` | Declares that this element can acquire a button press on its own surface or a descendant. This is a rule for future downs, not an operation on an existing capture. |
| `pointer_capture_descendants` | Declares an override for a host-supplied modifier. It applies within this subtree and takes precedence over default button declarations. |
| `pointer_capture_owner` | Returns the capture owner for the button at the end of event reduction, or `{}`. |
| `pointer_is_held` | Tests whether the given element is that button's current owner. Use it for drag styling instead of `is_hovered`. |
| `pointer_events` | Returns the frame's ordered `Pointer_Delivery` slice. Treat it as read-only and use it while building the frame; do not retain it across frames. Each delivery gives the owner, button, underlying event, and a `clicked` flag on qualifying ups. A move can be delivered once per captured button. |
| `pointer_is_pressed` / `pointer_is_released` / `pointer_is_cancelled` | Check whether a down, up, or cancellation was delivered to this element and button this frame. Several can be true in the same frame. `is_pressed` and `is_released` are the corresponding convenience queries. |
| `pointer_is_clicked` / `is_clicked` | Check for a qualifying release on this exact element. `is_click_in` / `is_click_outside` check the clicked target's position in the element tree, and `is_press_in` / `is_press_outside` do the equivalent for delivered downs. |
| `pointer_press_pos` / `pointer_release_pos` | Return the position of the latest matching down or up, or `{}` if absent. Pair them with the boolean queries to distinguish a missing event from position `(0, 0)`. |
| `pointer_delta` | Sums matching delivered motion deltas in this frame, including motion before a release. Use the event slice instead when the order or separate gestures matter. |

Global `mouse_is_*` queries describe sampled button state, not ownership. Use element-scoped queries for controls. Built-in sliders and scrollbars iterate the deliveries in order so an up from an earlier gesture cannot end a later one in the same frame.

## Implementation map

The router is in [`pointer.odin`](../pointer.odin). `Pointer_State` stores the pending queue, the frame's deliveries, the last position, a physical-down bitset, one capture handle per button, and the buttons eligible to click. Keeping physical-down separate from capture prevents a release from being reassigned if the original element disappears. The click-candidate set distinguishes a direct hit from a press redirected to an ancestor.

| Internal procedure | Role |
| --- | --- |
| `_pointer_frame_begin` | Clears frame deliveries, validates existing owners, then drains the ordered queue or synthesizes snapshot transitions. Snapshots route inferred motion before button transitions. Ordered mode also projects the current position, down set, and routed edges back onto the legacy mouse fields. |
| `_pointer_target_is_interactable` | Walks an owner's parent chain, rejecting missing or disconnected elements and any non-interactable ancestor. |
| `_pointer_hit_root` | Rejects an unlaid-out root and positions outside it, then starts hit testing. |
| `_pointer_hit` | Walks children from last to first, recursively descending through hit interactable bounds. If no child hits, returns the parent. |
| `_pointer_route` | Reduces one event: deduplicates button edges, selects the down owner, forwards captured moves, resolves release and click, routes wheel to the nearest opted-in ancestor, or clears all captures and physical-down state on host cancellation. |
| `_pointer_cancel_target` | Clears capture and click eligibility for every button held by this target and appends cancellation deliveries. It does not clear physical-down state on element removal; any later up simply clears that button. |
| `_pointer_handle` | Resolves an omitted handle to the current element for public queries. |
| `_pointer_find` | Scans deliveries backward for the latest event of a given type, owner, and button. |
| `_pointer_activation_in` | Searches delivered downs or qualifying clicks and walks the owning element's ancestors to implement the inside/outside helpers. |

`pxui.odin` connects this to the engine: `init` allocates the event buffers, `frame_begin` reduces input before resetting element frame fields, `_element_check_destroy` cancels captures on removal, and `shutdown` frees the buffers and resets the input state. Controls in `input.odin` and `layout.odin` do not access that state directly.
