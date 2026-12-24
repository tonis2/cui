<*
 Built-in drag-and-drop protocol: a widget starts a drag with `Ui.begin_drag`,
 potential targets accept it via `Widget.on_drag_over`, and releasing delivers
 `Widget.on_drop` while a floating label ghost follows the pointer.
*>
module cui;
import std::math;

<*
 Data carried by an in-flight drag-and-drop operation.
 Strings and `data` are borrowed and must outlive the drag.
*>
struct DragPayload
{
	String kind; // app-chosen category name, e.g. "asset" or "item"
	usz tag; // optional index/id
	any data; // optional borrowed typed pointer
	String label; // optional floating ghost pill caption
	Element* source; // optional initiating element (cleared if unmounted)
}

<*
 Recovers the typed pointer carried in `self.data`.

 @param $Type : `Expected payload type itself, not its pointer.`
 @return `Pointer to the payload.`
 @return? BAD_USER_DATA : `Unset or holding another type.`
*>
macro DragPayload.data_as(&self, $Type)
{
	if (try $Type* hit = anycast(self.data, $Type)) return hit;
	return BAD_USER_DATA~;
}

<*
 Starts a drag-and-drop operation using `button`, releasing any active pointer
 capture so hover/drop targets receive drag updates.

 @param payload : `Borrowed payload carried until drop or cancellation.`
 @param button : `Mouse button that must remain held.`
*>
fn void Ui.begin_drag(&self, DragPayload payload, MouseButton button = MouseButton.LEFT)
{
	self.dragging_payload = true;
	self.drag_payload = payload;
	self.drag_button = button;
	self.captured = null;
	if (self.drag_target != null && &self.drag_target.widget.paint)
	{
		self.drag_target.dirty.paint = true;
	}
	self.drag_target = null;
	self.request_frame_paint();
}

<*
 Cancels any active drag-and-drop operation and repaints the last target.
*>
fn void Ui.cancel_drag(&self)
{
	if (!self.dragging_payload) return;
	Element* old = self.drag_target;
	self.dragging_payload = false;
	self.drag_payload = { };
	self.drag_target = null;
	if (old != null && &old.widget.paint) old.dirty.paint = true;
	self.request_frame_paint();
}

<*
 Whether a drag-and-drop payload is currently in flight.

 @return `True while dragging.`
*>
fn bool Ui.is_dragging(&self) => self.dragging_payload;

<*
 Whether this element is the active accepted drop target for the current drag.

 @return `True when hovering this element with an accepted payload.`
*>
fn bool Element.is_drop_target(&self) => self.ui != null && self.ui.dragging_payload && self.ui.drag_target == self;

<*
 Updates the active drop target and optionally commits `on_drop` on release.

 @param hit : `Element currently under the pointer, or null.`
 @param released : `True on the frame the drag button was released.`
*>
fn void Ui.update_drag(&self, Element* hit, bool released)
{
	if (!self.dragging_payload) return;

	Element* accepted = null;
	for (Element* e = hit; e != null; e = e.parent)
	{
		if (e.is_disabled()) continue;
		if (&e.widget.on_drag_over)
		{
			Vec2 local = e.to_local(self.input.mouse);
			if (e.widget.on_drag_over(e, &self.drag_payload, local))
			{
				accepted = e;
				break;
			}
		}
	}

	if (accepted != self.drag_target)
	{
		if (self.drag_target != null && &self.drag_target.widget.paint) self.drag_target.dirty.paint = true;
		self.drag_target = accepted;
		if (accepted != null && &accepted.widget.paint) accepted.dirty.paint = true;
		self.request_frame_paint();
	}

	if (released)
	{
		if (self.drag_target != null && &self.drag_target.widget.on_drop)
		{
			Vec2 local = self.drag_target.to_local(self.input.mouse);
			(void)self.drag_target.widget.on_drop(self.drag_target, &self.drag_payload, local);
		}
		self.cancel_drag();
		return;
	}

	if (self.drag_payload.label.len > 0 && (self.input.mouse_delta.x != 0.0f || self.input.mouse_delta.y != 0.0f))
	{
		self.request_frame_paint();
	}
}

<*
 Appends a floating rounded pill ghost next to the pointer during an active
 drag when `drag_payload.label` is non-empty.
*>
fn void Ui.emit_drag_ghost(&self)
{
	if (!self.dragging_payload || self.drag_payload.label.len == 0) return;

	String label = self.drag_payload.label;
	float text_size = 13.0f;
	Vec2 pad = { 10.0f, 5.0f };
	Vec2 measured = self.text.measure(0, label, text_size);
	Vec2 pill_size = { math::max(measured.x + pad.x * 2.0f, 44.0f), math::max(measured.y + pad.y * 2.0f, 24.0f) };
	Vec2 at = self.media().clamp_rect(self.input.mouse + (Vec2){ 14.0f, 16.0f }, pill_size);

	Vec4 radii = { 6.0f, 6.0f, 6.0f, 6.0f };
	float blur = 8.0f;
	self.canvas.drawings.push(
		{
			.kind = DrawingKind.SHADOW,
			.border_width = blur,
			.size = pill_size + 2.0f * blur,
			.corner = at - blur,
			.params = radii,
			.color = { 0.0, 0.0, 0.0, 0.45 },
		}
	);
	self.canvas.drawings.push(
		{
			.kind = DrawingKind.RECT,
			.border_width = 1.0f,
			.size = pill_size,
			.corner = at,
			.params = radii,
			.color = { 0.16, 0.17, 0.22, 0.94 },
			.border_color = { 0.95, 0.60, 0.20, 1.0 },
		}
	);

	// Use a temporary local drawing push via an Element-free path only when a font is loaded.
	if (self.text.fonts.len() == 0) return;
	Element temp;
	temp.ui = self;
	temp.local_drawings.init(tmem, 0);
	Painter painter = { .element = &temp };
	painter.text(
		at + (pill_size - measured) * 0.5f,
		label,
		{ .size = text_size, .color = { 0.92, 0.93, 0.95, 1.0 } }
	);
	foreach (drawing : temp.local_drawings) self.canvas.drawings.push(drawing);
}
