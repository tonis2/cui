module cui;
import std::collections::list;
import std::math;

// Input: the interactivity layer. Windowing-agnostic — the embedder (the
// cui::vulkan reference renderer, or an engine) fills an InputFrame each
// frame and calls Ui.process_input, which:
// 
//   1. updates Ui.input — the queryable per-frame state ("context") any
//      widget can reach through elem.ui.input,
//   2. hit-tests the element tree and dispatches events to the optional
//      Widget callbacks (on_mouse / on_hover / on_key) with bubbling,
//   3. runs the optional per-frame update(dt) hook on every widget that
//      implements it.
// 
// Widgets react by mutating their state and calling elem.request_paint()
// (or request_layout) — the usual invalidation path does the rest.

// ---------------------------------------------------------------------------
// Event types

<*
 Mouse buttons. The ordinal indexes the `down` / `pressed` / `released` arrays
 on Input and InputFrame.
*>
enum MouseButton
{
	LEFT,
	RIGHT,
	MIDDLE,
}

<*
 What a MouseEvent reports. PRESS/RELEASE carry a button, SCROLL a wheel delta.
*>
enum MouseEventKind
{
	PRESS,
	RELEASE,
	MOVE,
	SCROLL,
}

<*
 One mouse event delivered to `Widget.on_mouse`. Hit-tested and bubbling: the
 deepest element under the pointer sees it first, and returning true consumes it
 (consuming a PRESS captures the pointer until that button releases).
*>
struct MouseEvent
{
	MouseEventKind kind;
	MouseButton button; // which button, for PRESS/RELEASE
	// Which modifiers were held when it happened — the same frame's
	// `Input.keys_down`, so a click and the Shift pressed with it agree.
	Modifiers mods;
	// For PRESS and RELEASE: 1 for a single click, 2 for the second press of a
	// double click, and so on — presses of the same button within
	// `DOUBLE_CLICK_TIME` and `DOUBLE_CLICK_SLOP` of the one before. The
	// RELEASE carries the count of the press it ends. 0 for MOVE and SCROLL.
	char clicks;
	Vec2 pos; // element-local position
	Vec2 absolute; // position in UI coordinates
	float scroll; // wheel delta, for SCROLL (positive = up)
	float scroll_x; // horizontal wheel delta, for SCROLL (positive = right)
	bool scroll_precise; // that scroll came from a trackpad, not a detented wheel
}

<*
 The modifier keys held during an event, either side of the keyboard.
*>
struct Modifiers
{
	bool shift;
	bool ctrl;
	bool alt;
	bool super;
}

<*
 Whether no modifier is held.

 @return `True when none of the four is down.`
*>
fn bool Modifiers.none(self) => !self.shift && !self.ctrl && !self.alt && !self.super;

<*
 How long after a press the next press of the same button counts as part of
 the same click, in seconds.
*>
const float DOUBLE_CLICK_TIME = 0.4;

<*
 How far the pointer may travel between the presses of a double click, in UI
 pixels.
*>
const float DOUBLE_CLICK_SLOP = 4.0;

<*
 One key edge delivered to `Widget.on_key` — press and release only; hold state
 lives in `Input.keys_down`.
*>
struct KeyEvent
{
	Key key;
	bool down; // true = pressed, false = released
}

<*
 Mouse cursor shape, resolved once per `process_input` from the hovered element
 chain: the deepest element whose `cursor` is not DEFAULT wins, and widgets ask
 for one with `Element.set_cursor` (Button is the worked example). Resolution
 runs after the frame's events are dispatched, so a shape that depends on what
 just happened — a handle closing its hand on the press that begins a drag — is
 right on the same frame. The embedder applies `Ui.cursor` to the OS after
 `process_input`.
*>
enum Cursor
{
	DEFAULT, // no preference — inherit from an ancestor, or ARROW
	ARROW,
	POINTING_HAND,
	IBEAM,
	CROSSHAIR,
	OPEN_HAND,
	CLOSED_HAND,
	RESIZE_H,
	RESIZE_V,
}

<*
 Key identifiers. Values are X11 keycodes, matching the EventKey.code of c3w so
 the reference renderer maps with `(Key)event_key.code`; engines with other key
 spaces translate to these constants.
*>
constdef Key : inline uint
{
	EMPTY         = 0,
	A             = 38,
	B             = 56,
	C             = 54,
	D             = 40,
	E             = 26,
	F             = 41,
	G             = 42,
	H             = 43,
	I             = 31,
	J             = 44,
	K             = 45,
	L             = 46,
	M             = 58,
	N             = 57,
	O             = 32,
	P             = 33,
	Q             = 24,
	R             = 27,
	S             = 39,
	T             = 28,
	U             = 30,
	V             = 55,
	W             = 25,
	X             = 53,
	Y             = 29,
	Z             = 52,
	KEY_0         = 19,
	KEY_1         = 10,
	KEY_2         = 11,
	KEY_3         = 12,
	KEY_4         = 13,
	KEY_5         = 14,
	KEY_6         = 15,
	KEY_7         = 16,
	KEY_8         = 17,
	KEY_9         = 18,
	ESCAPE        = 9,
	RETURN        = 36,
	SPACE         = 65,
	DELETE        = 119,
	TAB           = 23,
	BACKSPACE     = 22,
	INSERT        = 118,
	CAPS_LOCK     = 66,
	LEFT_SHIFT    = 50,
	RIGHT_SHIFT   = 62,
	LEFT_CTRL     = 37,
	RIGHT_CTRL    = 105,
	LEFT_ALT      = 64,
	RIGHT_ALT     = 108,
	LEFT_SUPER    = 133,
	RIGHT_SUPER   = 134,
	MENU          = 135,
	LEFT_ARROW    = 113,
	RIGHT_ARROW   = 114,
	UP_ARROW      = 111,
	DOWN_ARROW    = 116,
	NUMLOCK       = 77,
	NUM_0         = 90,
	NUM_1         = 87,
	NUM_2         = 88,
	NUM_3         = 89,
	NUM_4         = 83,
	NUM_5         = 84,
	NUM_6         = 85,
	NUM_7         = 79,
	NUM_8         = 80,
	NUM_9         = 81,
	KP_RETURN     = 104,
	KP_ADD        = 86,
	KP_SUBTRACT   = 82,
	KP_MULTIPLY   = 63,
	KP_DIVIDE     = 106,
	KP_DECIMAL    = 91,
	F1            = 67,
	F2            = 68,
	F3            = 69,
	F4            = 70,
	F5            = 71,
	F6            = 72,
	F7            = 73,
	F8            = 74,
	F9            = 75,
	F10           = 76,
	F11           = 95,
	F12           = 96,
	F13           = 97,
	F14           = 98,
	F15           = 99,
	F16           = 100,
	F17           = 101,
	F18           = 102,
	F19           = 103,
	F20           = 104,
	HOME          = 110,
	END           = 115,
	PAGE_UP       = 112,
	PAGE_DOWN     = 117,
	MINUS         = 20,
	EQUALS        = 21,
	LEFT_BRACKET  = 34,
	RIGHT_BRACKET = 35,
	BACKSLASH     = 51,
	SEMICOLON     = 47,
	APOSTROPHE    = 48,
	GRAVE         = 49,
	COMMA         = 59,
	PERIOD        = 60,
	SLASH         = 61,
	SCROLL_LOCK   = 78,
	PAUSE         = 127,
	PRINT_SCREEN  = 107,
}

// ---------------------------------------------------------------------------
// Per-frame state, and what the embedder feeds in

<*
 Per-frame input state, live on Ui as `ui.input` — readable from any widget via
 `elem.ui`. This is the "context" a widget polls in `update()`.

 Note that `paint()` output is cached: a widget reading this from `paint()` will
 not see it change. React in the event callbacks or in `update()`, then call
 `request_paint()`.
*>
struct Input
{
	Vec2 mouse; // UI coordinates (top-left origin, pixels)
	Vec2 mouse_delta;
	bool[3] down; // level state, indexed by MouseButton.ordinal
	bool[3] pressed; // edge: went down this frame
	bool[3] released; // edge: went up this frame
	float scroll; // wheel delta this frame
	float scroll_x; // horizontal wheel delta this frame
	bool scroll_precise; // that scroll came from a trackpad, not a detented wheel
	String text; // UTF-8 typed this frame (borrowed from embedder)
	float time; // seconds since the Ui started processing input
	float dt;
	Key[] keys_down; // all currently held keys (borrowed, this frame)
}

<*
 Whether a key is held right now — the level query, as against the edges
 delivered to `Widget.on_key`.

 @param key : `The key to test.`
 @return `True while the key is down.`
*>
fn bool Input.key_down(&self, Key key)
{
	foreach (k : self.keys_down) if (k == key) return true;
	return false;
}

<*
 The modifiers held right now.

 @return `Shift, Ctrl, Alt and Super, either side.`
*>
fn Modifiers Input.modifiers(&self)
{
	return {
		.shift = self.key_down(LEFT_SHIFT) || self.key_down(RIGHT_SHIFT),
		.ctrl = self.key_down(LEFT_CTRL) || self.key_down(RIGHT_CTRL),
		.alt = self.key_down(LEFT_ALT) || self.key_down(RIGHT_ALT),
		.super = self.key_down(LEFT_SUPER) || self.key_down(RIGHT_SUPER),
	};
}

<*
 Abstract navigation action for keyboard and gamepad focus control.
*>
enum NavAction : char
{
	NONE,
	UP,
	DOWN,
	LEFT,
	RIGHT,
	ACCEPT,
	CANCEL,
	NEXT,
	PREV,
}

<*
 Everything the embedder knows about input this frame, in UI coordinates
 (top-left origin, pixels). Fill one per frame and hand it to
 `Ui.process_input`; the reference renderer does this from c3w events.
*>
struct InputFrame
{
	Vec2 mouse;
	bool[3] buttons; // level state per MouseButton
	float scroll;
	float scroll_x;
	// Whether this frame's scroll came from a trackpad or Magic Mouse rather
	// than a wheel with detents. The two are not the same quantity in different
	// units: a notch is about one unit, a trackpad flick is tens of points
	// between two frames. Anything that scales a scroll — a 3D zoom especially —
	// is calm under one device and violent under the other unless it can tell
	// them apart. Embedders with no way to know leave it false.
	bool scroll_precise;
	String text;
	Key[] keys_down;
	NavAction nav; // optional abstract nav/gamepad action for this frame
}

// ---------------------------------------------------------------------------
// Dispatch

<*
 Updates `ui.input`, hit-tests the tree and dispatches this frame of input to
 the widget callbacks (`on_mouse` / `on_hover` / `on_key`, with bubbling), then
 runs `update(dt)` on every widget implementing it.

 Call once per frame, before mutating the tree and before `Ui.flush`. Handlers
 may unmount elements from their own subtree; do not structurally modify
 unrelated parts of the tree from inside a handler.

 @param frame : `What the embedder knows about input this frame, in UI coordinates.`
 @param dt : `Seconds since the last frame — passed on to update().`
*>
fn void Ui.process_input(&self, InputFrame frame, float dt)
{
	Input* input = &self.input;

	input.dt = dt;
	input.time += dt;
	input.mouse_delta = frame.mouse - input.mouse;
	input.mouse = frame.mouse;
	input.scroll = frame.scroll;
	input.scroll_x = frame.scroll_x;
	input.scroll_precise = frame.scroll_precise;
	input.text = frame.text;

	// Held keys are level state like the buttons, and are published here —
	// before any dispatch — so a handler asking `key_down(LEFT_CTRL)` is asking
	// about the frame it is being called for. Published later, it would answer
	// with the previous frame's set, and a chord whose two keys arrive in one
	// frame (the queue drained them together, or the modifier and the click
	// landed between the same two frames) would be read as the bare key: Ctrl+A
	// as A. Re-pointed at `held_keys` once the edges are diffed below, since
	// `frame.keys_down` is only borrowed for the call.
	input.keys_down = frame.keys_down;

	for (sz b = 0; b < 3; b++)
	{
		input.pressed[b] = frame.buttons[b] && !input.down[b];
		input.released[b] = !frame.buttons[b] && input.down[b];
		input.down[b] = frame.buttons[b];
	}

	// Hover: the deepest element under the mouse; enter/leave on change.
	// Keep self.hovered updated even on disabled elements so enclosing tooltips
	// still work, while suppressing hover callbacks on disabled controls.
	Element* hit = self.hit_test(input.mouse);
	if (hit != self.hovered)
	{
		Element* old = self.hovered;
		self.hovered = hit;
		if (old && !old.is_disabled() && &old.widget.on_hover) old.widget.on_hover(old, false);
		if (hit && !hit.is_disabled() && &hit.widget.on_hover) hit.widget.on_hover(hit, true);
	}

	// While a press is being held by a consumer, everything routes to it —
	// drags keep working when the pointer leaves the element.
	Element* target = self.captured ? self.captured : hit;

	Modifiers mods = input.modifiers();

	// While a drag-and-drop payload is active, route mouse movement/release to
	// drag targets instead of normal widget press/move/release dispatch.
	if (self.dragging_payload)
	{
		bool drag_released = !input.down[self.drag_button.ordinal];
		self.update_drag(hit, drag_released);
	}
	else
	{
		// Either axis is a scroll. A horizontal-only swipe on a trackpad moves
		// nothing vertically, and gating on `scroll` alone would drop it entirely.
		if ((input.scroll != 0 || input.scroll_x != 0) && target)
		{
			self.dispatch_mouse(
				target,
				{
					.kind = SCROLL,
					.mods = mods,
					.absolute = input.mouse,
					.scroll = input.scroll,
					.scroll_x = input.scroll_x,
					.scroll_precise = input.scroll_precise,
				}
			);
		}

		for (sz b = 0; b < 3; b++)
		{
			MouseButton button = MouseButton::from_ordinal(b);
			if (input.pressed[b])
			{
				// A press close enough in time and place to the last one of the same
				// button continues its click; anything else starts a new one.
				bool again = self.click_count[b] > 0
					&& input.time - self.click_time[b] <= DOUBLE_CLICK_TIME
					&& (input.mouse - self.click_at[b]).length() <= DOUBLE_CLICK_SLOP;
				self.click_count[b] = again && self.click_count[b] < 255 ? self.click_count[b] + 1 : 1;
				self.click_time[b] = input.time;
				self.click_at[b] = input.mouse;

				if (button == MouseButton.LEFT) self.update_focus(hit);
				Element* consumer = self.dispatch_mouse(
					target,
					{ .kind = PRESS, .button = button, .mods = mods, .clicks = self.click_count[b], .absolute = input.mouse }
				);
				if (consumer && !self.captured)
				{
					self.captured = consumer;
					self.capture_button = button;
				}
			}
			if (input.released[b])
			{
				self.dispatch_mouse(target, { .kind = RELEASE, .button = button, .mods = mods, .clicks = self.click_count[b], .absolute = input.mouse });
				if (self.captured && button == self.capture_button) self.captured = null;
			}
		}

		if ((input.mouse_delta.x != 0 || input.mouse_delta.y != 0) && target)
		{
			self.dispatch_mouse(target, { .kind = MOVE, .mods = mods, .absolute = input.mouse });
		}
	}

	// Key edges: diff the held-key set against last frame, deliver to the
	// focused element (bubbling up from it), then Tab traversal, then shortcuts.
	foreach (key : frame.keys_down)
	{
		if (key_in(self.held_keys.array_view(), key)) continue;
		if (self.dragging_payload && key == Key.ESCAPE)
		{
			self.cancel_drag();
			self.taken_keys.push(key);
			continue;
		}
		bool consumed = self.dispatch_key({ .key = key, .down = true });
		if (!consumed && key == Key.TAB)
		{
			consumed = self.focus_step(mods.shift ? -1 : 1);
		}
		if (self.dispatch_shortcut(key, mods, consumed)) consumed = true;
		if (consumed) self.taken_keys.push(key);
	}
	foreach (key : self.held_keys)
	{
		if (!key_in(frame.keys_down, key)) self.dispatch_key({ .key = key, .down = false });
	}
	// A taken key stays taken until it is let go: the release, and every frame
	// it is held in between, belong to whoever took the press.
	for (sz i = self.taken_keys.len() - 1; i >= 0; i--)
	{
		if (!key_in(frame.keys_down, self.taken_keys[i])) self.taken_keys.remove_at(i);
	}
	self.held_keys.clear();
	foreach (key : frame.keys_down) self.held_keys.push(key);

	// Same contents, an array the Ui owns: `update()` hooks run below and app
	// code runs after the call, both outliving the embedder's per-frame buffer.
	input.keys_down = self.held_keys.array_view();

	if (frame.nav != NavAction.NONE) (void)self.navigate(frame.nav);

	// Per-frame tick for widgets implementing update().
	if (self.root) self.tick(self.root, dt);

	// Effective cursor: the deepest hovered element with a preference wins.
	// 
	// Last, after every handler and every update has run, because a widget that
	// changes shape in response to input is the common case and resolving before
	// the dispatch would show the answer to the previous frame's question. The
	// tree is not rebuilt until the flush, so `hovered` is still a live element
	// here even when a handler has just condemned it.
	if (self.dragging_payload)
	{
		self.cursor = self.drag_target != null ? Cursor.CLOSED_HAND : Cursor.ARROW;
		return;
	}
	self.cursor = Cursor.ARROW;
	if (self.hovered != null && !self.hovered.is_disabled())
	{
		for (Element* e = self.hovered; e != null; e = e.parent)
		{
			if (e.cursor != Cursor.DEFAULT)
			{
				self.cursor = e.cursor;
				break;
			}
		}
	}
}

<*
 Bubbles the event from `element` toward the root; each widget gets the position
 translated into its own local space, seen through any transform above it
 (`Element.to_local`).

 @param element : `The deepest element the event is aimed at — usually the hit-test result.`
 @param event : `The event, with its absolute position set; the element-local pos is filled in per widget.`
 @return `The element that consumed the event, or null if nobody did.`
*>
fn Element* Ui.dispatch_mouse(&self, Element* element, MouseEvent event)
{
	bool started_disabled = element != null && element.is_disabled();
	for (Element* e = element; e != null; e = e.parent)
	{
		if (e.is_disabled()) continue;
		// Block presses/releases/moves from leaking through a disabled control
		// to non-disabled ancestors, while letting wheel scroll reach Scroll.
		if (started_disabled && event.kind != MouseEventKind.SCROLL) return null;
		if (&e.widget.on_mouse)
		{
			event.pos = e.to_local(event.absolute);
			if (e.widget.on_mouse(e, event)) return e;
		}
	}
	return null;
}

<*
 Delivers a key edge to the focused element, bubbling toward the root until a
 widget consumes it. A no-op when nothing is focused.

 @param event : `The key edge to deliver.`
 @return `True when a widget consumed it.`
*>
fn bool Ui.dispatch_key(&self, KeyEvent event)
{
	for (Element* e = self.focused; e != null; e = e.parent)
	{
		if (e.is_disabled()) continue;
		if (&e.widget.on_key)
		{
			if (e.widget.on_key(e, event)) return true;
		}
	}
	return false;
}

<*
 Whether a held key is the interface's: its press was consumed by a widget, so
 an embedder that also routes keys elsewhere — game controls, app shortcuts —
 should leave it alone until it is released. A key no widget took is free, even
 while a widget has the focus: a node editor that does nothing with Ctrl+S
 leaves Ctrl+S to the application around it.

 @param key : `The key.`
 @return `True while the key is held and a widget took its press.`
*>
fn bool Ui.key_taken(&self, Key key) => key_in(self.taken_keys.array_view(), key);

<*
 The deepest element whose rect contains the point, searched in reverse paint
 order so the visually-topmost one wins — skipping any element that set
 `ignores_pointer` from its layout.

 Uses the absolute origins stored by the last emit, and sees through
 `set_transform`: the point is mapped back through each element's transform on
 the way down, so a widget inside a zoomed canvas is hit where it is drawn (2D
 affine only — see transform.c3). A clipping element gates by its rect only — a
 point in a clipped-away rounded corner still hits.

 @param point : `The position in UI coordinates.`
 @return `The element under the point, or null.`
*>
fn Element* Ui.hit_test(&self, Vec2 point)
{
	if (self.root == null) return null;
	return self.hit_test_element(self.root, point);
}

<*
 Hit-tests one subtree — the recursive half of `hit_test`.

 @param element : `The subtree root to test.`
 @param point : `The position in the parent's layout space — UI coordinates at the root.`
 @return `The deepest element in this subtree under the point, or null.`
*>
fn Element* Ui.hit_test_element(&self, Element* element, Vec2 point)
{
	if (element.hidden) return null;
	if (element.transform_slot != NO_TRANSFORM && !element.transform_content)
	{
		point = untransform_point(element.placed_transform(), point);
	}
	Vec2 local = point - element.absolute;
	// The children of a content transform are tested in its transformed space;
	// the element's own rect and clip stay in the space it was laid out in.
	Vec2 inner = point;
	if (element.transform_slot != NO_TRANSFORM && element.transform_content)
	{
		inner = untransform_point(element.placed_transform(), point);
	}
	if (element.clips)
	{
		// Outside the clip nothing is visible, so nothing is hittable — not
		// even children whose own rects contain the point.
		if (!element.contains_local(local)) return null;
	}
	// Raised children first, because the search runs in reverse PAINT order and
	// a raise is a change to the paint order — an open dropdown has to take the
	// click that lands on the field it is covering. `raise_path`, not `raised`,
	// for the reason emit uses it: the raise belongs to the whole branch down to
	// the popup, not only to the widget that opened it.
	foreach_r (child : element.children)
	{
		if (!child.raise_path) continue;
		Element* hit = self.hit_test_element(child, inner);
		if (hit) return hit;
	}
	foreach_r (child : element.children)
	{
		if (child.raise_path) continue;
		Element* hit = self.hit_test_element(child, inner);
		if (hit) return hit;
	}

	// Children first, then self — so `ignores_pointer` makes only this element
	// transparent, and its interactive descendants still get their events.
	if (element.ignores_pointer) return null;

	return element.contains_local(local) ? element : null;
}

<*
 Focuses the deepest element at or above `hit` whose widget implements
 `on_key` — what a left press does automatically. Clears the focus when there is
 no such element.

 @param hit : `The element under the pointer, or null.`
*>
fn void Ui.update_focus(&self, Element* hit)
{
	if (hit != null && hit.is_disabled())
	{
		self.set_focus(null, false);
		return;
	}
	for (Element* e = hit; e != null; e = e.parent)
	{
		if (&e.widget.on_key)
		{
			self.set_focus(e, false);
			return;
		}
	}
	self.set_focus(null, false);
}

fn Element* find_focus_trap(Element* element) @local
{
	if (element.hidden || element.disabled) return null;
	Element* found = element.focus_trap ? element : null;
	foreach (child : element.children)
	{
		if (child.raise_path) continue;
		Element* inner = find_focus_trap(child);
		if (inner != null) found = inner;
	}
	foreach (child : element.children)
	{
		if (!child.raise_path) continue;
		Element* inner = find_focus_trap(child);
		if (inner != null) found = inner;
	}
	return found;
}

fn void collect_focusables(Element* element, List{Element*}* out) @local
{
	if (element.hidden || element.disabled) return;
	if (element.focusable && element.size.x > 0.0f && element.size.y > 0.0f)
	{
		out.push(element);
	}
	foreach (child : element.children)
	{
		if (child.raise_path) continue;
		collect_focusables(child, out);
	}
	foreach (child : element.children)
	{
		if (!child.raise_path) continue;
		collect_focusables(child, out);
	}
}

<*
 Moves focus forward (`delta > 0`) or backward (`delta < 0`) through focusable
 elements in paint order, wrapping around at both ends and respecting active
 `focus_trap` scopes (e.g. modal dialogs).

 @param delta : `Direction to step (> 0 forward, < 0 backward).`
 @return `True when focus landed on an element.`
*>
fn bool Ui.focus_step(&self, int delta)
{
	if (self.root == null || delta == 0) return false;
	Element* scope = find_focus_trap(self.root);
	if (!scope) scope = self.root;
	@pool()
	{
		List{Element*} list;
		list.tinit();
		collect_focusables(scope, &list);
		sz count = list.len();
		if (count == 0) return false;

		sz current = -1;
		for (sz i = 0; i < count; i++)
		{
			if (list[i] == self.focused)
			{
				current = i;
				break;
			}
		}

		sz next;
		if (current < 0)
		{
			next = delta > 0 ? 0 : count - 1;
		}
		else
		{
			next = (current + (delta > 0 ? 1 : -1) + count) % count;
		}
		self.set_focus(list[next], true);
		return true;
	};
}

<*
 Moves focus geometrically to the best focusable neighbor in unit direction `dir`.

 @param dir : `Unit direction vector ({1,0}, {-1,0}, {0,1}, or {0,-1}).`
 @return `True when focus moved to a candidate.`
*>
fn bool Ui.focus_dir(&self, Vec2 dir)
{
	if (self.root == null) return false;
	Element* scope = find_focus_trap(self.root);
	if (!scope) scope = self.root;
	@pool()
	{
		List{Element*} list;
		list.tinit();
		collect_focusables(scope, &list);
		if (list.len() == 0) return false;

		if (self.focused == null || !scope.holds(self.focused))
		{
			self.set_focus(list[0], true);
			return true;
		}

		DriveTarget from = self.focused.drive_target();
		Vec2 origin = from.center();
		Vec2 perp_axis = { -dir.y, dir.x };
		float from_p_lo = math::min(from.min.x * perp_axis.x + from.min.y * perp_axis.y, from.max.x * perp_axis.x + from.max.y * perp_axis.y);
		float from_p_hi = math::max(from.min.x * perp_axis.x + from.min.y * perp_axis.y, from.max.x * perp_axis.x + from.max.y * perp_axis.y);

		Element* best = null;
		float best_score = float::max;
		foreach (cand : list)
		{
			if (cand == self.focused) continue;
			DriveTarget to = cand.drive_target();
			Vec2 delta = to.center() - origin;
			float along = delta.x * dir.x + delta.y * dir.y;
			if (along <= 1.0f) continue;

			float perp = math::abs(delta.x * perp_axis.x + delta.y * perp_axis.y);
			float to_p_lo = math::min(to.min.x * perp_axis.x + to.min.y * perp_axis.y, to.max.x * perp_axis.x + to.max.y * perp_axis.y);
			float to_p_hi = math::max(to.min.x * perp_axis.x + to.min.y * perp_axis.y, to.max.x * perp_axis.x + to.max.y * perp_axis.y);
			bool overlaps = to_p_hi >= from_p_lo && from_p_hi >= to_p_lo;
			if (!overlaps && along < perp * 0.25f) continue;

			float score = along + perp * 2.5f;
			if (score < best_score)
			{
				best_score = score;
				best = cand;
			}
		}
		if (best == null) return false;
		self.set_focus(best, true);
		return true;
	};
}

fn bool Ui.dispatch_tap_key(&self, Key key)
{
	bool consumed = self.dispatch_key({ .key = key, .down = true });
	(void)self.dispatch_key({ .key = key, .down = false });
	return consumed;
}

<*
 Executes an abstract keyboard/gamepad navigation action against the focused element.

 @param action : `Navigation command to dispatch.`
 @return `True when the action was handled or moved focus.`
*>
fn bool Ui.navigate(&self, NavAction action)
{
	switch (action)
	{
		case NONE:
			return false;
		case NEXT:
			return self.focus_step(1);
		case PREV:
			return self.focus_step(-1);
		case UP:
			if (self.dispatch_tap_key(Key.UP_ARROW)) return true;
			return self.focus_dir({ 0.0f, -1.0f });
		case DOWN:
			if (self.dispatch_tap_key(Key.DOWN_ARROW)) return true;
			return self.focus_dir({ 0.0f, 1.0f });
		case LEFT:
			if (self.dispatch_tap_key(Key.LEFT_ARROW)) return true;
			return self.focus_dir({ -1.0f, 0.0f });
		case RIGHT:
			if (self.dispatch_tap_key(Key.RIGHT_ARROW)) return true;
			return self.focus_dir({ 1.0f, 0.0f });
		case ACCEPT:
			return self.dispatch_tap_key(Key.RETURN);
		case CANCEL:
			return self.dispatch_tap_key(Key.ESCAPE);
	}
}

<*
 Runs the optional per-frame `update(dt)` hook on every widget in the subtree.

 @param element : `The subtree root to tick.`
 @param dt : `Seconds since the last frame.`
*>
fn void Ui.tick(&self, Element* element, float dt)
{
	if (&element.widget.update) element.widget.update(element, dt);
	foreach (child : element.children) self.tick(child, dt);
}

<*
 Whether a key appears in a held-key set.

 @param keys : `The set to search.`
 @param key : `The key to look for.`
 @return `True if the key is in the set.`
*>
fn bool key_in(Key[] keys, Key key)
{
	foreach (k : keys) if (k == key) return true;
	return false;
}