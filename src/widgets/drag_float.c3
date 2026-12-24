<*
 Scrubbable numeric field: drag horizontally to adjust, or click to type an exact
 number. Supports optional clamping (`min < max`), Shift fine-tuning, Ctrl
 snapping, Esc cancellation, and an optional left accent stripe (e.g. X/Y/Z).
*>
module cui::widgets;
import cui;
import std::io;
import std::math;

const usz DRAG_EDIT_CAP = 64;

<*
 Visual style for `DragFloat`. A zero `height` selects the active `Theme` or
 `DEFAULT_DRAG_FLOAT_STYLE` wholesale.
*>
struct DragFloatStyle
{
	Color background;
	Color hover;
	Color border;
	Color border_focused;
	Color fill; // subtle progress fill when bounded (`min < max`)
	Color text;
	Color label_color;
	Color dim_color;
	Color selection;
	Color caret;
	Vec4 border_radius;
	float border_width;
	FontId font;
	float text_size;
	float height; // 0 = resolve from Theme or DEFAULT_DRAG_FLOAT_STYLE
	float pad_x;
	float accent_width;
	float caret_width;
}

const DragFloatStyle DEFAULT_DRAG_FLOAT_STYLE = {
	.background = { 0.20, 0.22, 0.28, 1.0 },
	.hover = { 0.28, 0.31, 0.40, 1.0 },
	.border = { 0.28, 0.30, 0.38, 1.0 },
	.border_focused = { 0.95, 0.60, 0.20, 1.0 },
	.fill = { 0.95, 0.60, 0.20, 0.22 },
	.text = { 0.92, 0.93, 0.95, 1.0 },
	.label_color = { 0.55, 0.58, 0.66, 1.0 },
	.dim_color = { 0.42, 0.44, 0.50, 1.0 },
	.selection = { 0.95, 0.60, 0.20, 0.35 },
	.caret = { 0.92, 0.93, 0.95, 1.0 },
	.border_radius = { 4.0, 4.0, 4.0, 4.0 },
	.border_width = 1.0,
	.text_size = 13.0,
	.height = 24.0,
	.pad_x = 8.0,
	.accent_width = 3.0,
	.caret_width = 1.0,
};

<*
 Returns this style when `height > 0`, otherwise `DEFAULT_DRAG_FLOAT_STYLE`.
*>
fn DragFloatStyle DragFloatStyle.resolved(self)
{
	return self.height > 0.0f ? self : DEFAULT_DRAG_FLOAT_STYLE;
}

<*
 Returns this style when `height > 0`, otherwise the watched `Theme` style or
 `DEFAULT_DRAG_FLOAT_STYLE`.

 @param elem : `The element querying the style.`
*>
fn DragFloatStyle DragFloatStyle.resolved_for(self, Element* elem)
{
	if (self.height > 0.0f) return self;
	if (try theme = theme_of(elem)) return theme.drag_float_style();
	return DEFAULT_DRAG_FLOAT_STYLE;
}

<*
 Element-aware slider callback used by composite inspector controls such as `VecField`.
*>
alias OnSlideElem = fn void(Element* elem, float value);

<*
 Scrubbable floating-point inspector input with click-to-type editing.
*>
struct DragFloat (Widget)
{
	String label; // optional left caption; borrowed
	String suffix; // optional unit suffix when not editing; borrowed
	Color accent; // optional left edge strip color (alpha > 0)
	float value;
	float min; // bounded when min < max
	float max;
	float speed; // units per px dragged; 0 = auto
	float step; // optional snap step; 0 = continuous (Ctrl snaps to 1.0)
	uint decimals; // displayed decimal digits, capped at 4
	bool disabled;
	Vec2 size; // x == 0 fills width; y == 0 uses style.height
	DragFloatStyle style;
	OnSlide on_change; // fired during scrub drags and edit commits
	OnSlide on_commit; // fired once on drag release or edit commit if value changed
	OnSlideElem on_change_elem; // element-aware twin of on_change
	OnSlideElem on_commit_elem; // element-aware twin of on_commit

	DragTracker drag;
	float drag_start_value;
	bool hovered;
	bool editing;
	char[DRAG_EDIT_CAP] edit_buf;
	usz edit_len;
	usz caret;
	usz anchor;
}

fn bool DragFloat.bounded(&self) => self.min < self.max;

fn float DragFloat.clamp_value(&self, float v)
{
	if (!self.bounded()) return v;
	return math::clamp(v, self.min, self.max);
}

fn float DragFloat.snap_value(&self, float v, float snap)
{
	if (snap <= 0.0f) return self.clamp_value(v);
	float q = math::floor(v / snap + 0.5f) * snap;
	return self.clamp_value(q);
}

fn String DragFloat.format_value(&self, char[] buf, bool with_suffix)
{
	uint digits = self.decimals <= 4 ? self.decimals : 4;
	char[] out;
	switch (digits)
	{
		case 0: out = io::bprintf(buf, "%.0f", self.value) ?? "";
		case 1: out = io::bprintf(buf, "%.1f", self.value) ?? "";
		case 2: out = io::bprintf(buf, "%.2f", self.value) ?? "";
		case 3: out = io::bprintf(buf, "%.3f", self.value) ?? "";
		default: out = io::bprintf(buf, "%.4f", self.value) ?? "";
	}
	if (with_suffix && self.suffix.len > 0 && out.len < buf.len)
	{
		sz copy_n = math::min(self.suffix.len, buf.len - out.len);
		mem::copy(&buf[out.len], self.suffix.ptr, copy_n);
		return (String)buf[:out.len + copy_n];
	}
	return (String)out;
}

fn bool is_numeric_char(char c) @local
{
	return (c >= '0' && c <= '9') || c == '.' || c == '-' || c == '+' || c == 'e' || c == 'E';
}

fn void DragFloat.replace_range(&self, usz start, usz end, String insert)
{
	if (start > end)
	{
		usz tmp = start;
		start = end;
		end = tmp;
	}
	if (end > self.edit_len) end = self.edit_len;
	if (start > end) start = end;

	usz removed = end - start;
	usz room = DRAG_EDIT_CAP - (self.edit_len - removed);
	usz add = math::min((usz)insert.len, room);
	usz tail = self.edit_len - end;
	if (tail > 0)
	{
		mem::move(&self.edit_buf[start + add], &self.edit_buf[end], (sz)tail);
	}
	if (add > 0)
	{
		mem::copy(&self.edit_buf[start], insert.ptr, (sz)add);
	}
	self.edit_len = self.edit_len - removed + add;
	self.caret = start + add;
	self.anchor = self.caret;
}

fn void DragFloat.insert_filtered(&self, String text)
{
	char[DRAG_EDIT_CAP] filtered;
	usz n = 0;
	for (usz i = 0; i < text.len && n < filtered.len; i++)
	{
		if (is_numeric_char(text[i])) filtered[n++] = text[i];
	}
	if (n == 0) return;
	self.replace_range(self.anchor, self.caret, (String)filtered[:n]);
}

fn void DragFloat.enter_edit(&self, Element* elem)
{
	String s = self.format_value(self.edit_buf[..], false);
	self.edit_len = s.len;
	self.anchor = 0;
	self.caret = self.edit_len;
	self.editing = true;
	elem.request_focus();
	elem.set_cursor(Cursor.IBEAM);
	elem.request_paint();
}

fn void DragFloat.commit_edit(&self, Element* elem)
{
	float before = self.value;
	String text = ((String)self.edit_buf[:self.edit_len]).trim();
	if (try double parsed = text.to_double())
	{
		float next = self.clamp_value((float)parsed);
		if (!math::is_nan(next) && !math::is_inf(next)) self.value = next;
	}
	self.editing = false;
	elem.set_cursor(self.hovered ? Cursor.RESIZE_H : Cursor.DEFAULT);
	elem.request_paint();
	if (self.value != before)
	{
		if (self.on_change) self.on_change(elem.ui, self.value);
		if (self.on_change_elem) self.on_change_elem(elem, self.value);
		if (self.on_commit) self.on_commit(elem.ui, self.value);
		if (self.on_commit_elem) self.on_commit_elem(elem, self.value);
	}
}

fn void DragFloat.cancel_edit(&self, Element* elem)
{
	self.editing = false;
	elem.set_cursor(self.hovered ? Cursor.RESIZE_H : Cursor.DEFAULT);
	elem.request_paint();
}

<*
 Sizes width to fill when zero and height to `style.height` when zero.

 @param elem : `The element this widget is attached to.`
 @param constraints : `The size range offered by the parent.`
 @return `The resolved field size.`
*>
fn Vec2 DragFloat.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	DragFloatStyle s = self.style.resolved_for(elem);
	return constraints.constrain(
		{
			self.size.x > 0.0f ? self.size.x : constraints.max.x,
			self.size.y > 0.0f ? self.size.y : s.height,
		}
	);
}

<*
 Paints the box, optional accent stripe and bounded fill, label, value, and edit selection/caret.

 @param elem : `The element this widget is attached to.`
 @param painter : `The painter collecting this element's drawings.`
*>
fn void DragFloat.paint(&self, Element* elem, Painter* painter) @dynamic
{
	DragFloatStyle s = self.style.resolved_for(elem);
	if (elem.size.x <= 0.0f || elem.size.y <= 0.0f) return;

	Color bg = (self.hovered && !self.disabled && !self.editing) ? s.hover : s.background;
	Color border = self.editing ? s.border_focused : s.border;
	painter.rect(
		{ 0.0f, 0.0f },
		elem.size,
		{
			.color = bg,
			.border_color = border,
			.border_width = s.border_width,
			.border_radius = s.border_radius,
		}
	);

	if (!self.editing && self.bounded() && ((Vec4)s.fill).w > 0.0f)
	{
		float t = math::clamp((self.value - self.min) / (self.max - self.min), 0.0f, 1.0f);
		if (t > 0.0f)
		{
			painter.rect(
				{ 0.0f, 0.0f },
				{ elem.size.x * t, elem.size.y },
				{ .color = s.fill, .border_radius = s.border_radius }
			);
		}
	}

	float left_pad = s.pad_x;
	if (((Vec4)self.accent).w > 0.0f && s.accent_width > 0.0f)
	{
		painter.rect(
			{ 0.0f, 0.0f },
			{ math::min(s.accent_width, elem.size.x), elem.size.y },
			{ .color = self.accent, .border_radius = { s.border_radius.x, 0.0f, 0.0f, s.border_radius.w } }
		);
		left_pad += s.accent_width * 0.5f;
	}

	Color ink = self.disabled ? s.dim_color : s.text;
	if (self.editing)
	{
		String shown = (String)self.edit_buf[:self.edit_len];
		Vec2 line = elem.ui.text.measure(s.font, shown.len > 0 ? shown : "0", s.text_size);
		float text_y = (elem.size.y - line.y) * 0.5f;

		if (self.anchor != self.caret)
		{
			usz lo = math::min(self.anchor, self.caret);
			usz hi = math::max(self.anchor, self.caret);
			float x0 = left_pad + elem.ui.text.measure(s.font, shown[:lo], s.text_size).x;
			float x1 = left_pad + elem.ui.text.measure(s.font, shown[:hi], s.text_size).x;
			painter.rect({ x0, text_y }, { math::max(x1 - x0, 1.0f), line.y }, { .color = s.selection });
		}

		if (shown.len > 0)
		{
			painter.text({ left_pad, text_y }, shown, { .font = s.font, .size = s.text_size, .color = ink });
		}
		float caret_x = left_pad + elem.ui.text.measure(s.font, shown[:self.caret], s.text_size).x;
		painter.rect({ caret_x, text_y }, { s.caret_width, line.y }, { .color = s.caret });
		return;
	}

	char[DRAG_EDIT_CAP] buf;
	String shown = self.format_value(buf[..], true);
	Vec2 val_size = elem.ui.text.measure(s.font, shown, s.text_size);
	float val_y = (elem.size.y - val_size.y) * 0.5f;

	if (self.label.len > 0)
	{
		Vec2 lbl_size = elem.ui.text.measure(s.font, self.label, s.text_size);
		painter.text(
			{ left_pad, (elem.size.y - lbl_size.y) * 0.5f },
			self.label,
			{ .font = s.font, .size = s.text_size, .color = self.disabled ? s.dim_color : s.label_color }
		);
		painter.text(
			{ math::max(elem.size.x - s.pad_x - val_size.x, left_pad + lbl_size.x + 4.0f), val_y },
			shown,
			{ .font = s.font, .size = s.text_size, .color = ink }
		);
	}
	else
	{
		painter.text(
			{ math::max((elem.size.x - val_size.x) * 0.5f, left_pad), val_y },
			shown,
			{ .font = s.font, .size = s.text_size, .color = ink }
		);
	}
	if (!self.editing) paint_focus_ring(elem, painter, s.border_radius);
}

fn void DragFloat.mount(&self, Element* elem) @dynamic
{
	elem.focusable = true;
}

<*
 Updates hover appearance and horizontal resize cursor.

 @param elem : `The element this widget is attached to.`
 @param entered : `True on enter, false on leave.`
*>
fn void DragFloat.on_hover(&self, Element* elem, bool entered) @dynamic
{
	self.hovered = entered;
	if (!self.disabled && entered)
	{
		elem.set_cursor(self.editing ? Cursor.IBEAM : Cursor.RESIZE_H);
	}
	else if (!entered && !self.drag.active() && !self.editing)
	{
		elem.set_cursor(Cursor.DEFAULT);
	}
	elem.request_paint();
}

<*
 Handles horizontal scrubbing drags and click-to-type activation.

 @param elem : `The element this widget is attached to.`
 @param event : `The mouse event.`
 @return `True when the event was consumed.`
*>
fn bool DragFloat.on_mouse(&self, Element* elem, MouseEvent event) @dynamic
{
	if (self.disabled) return event.kind == MouseEventKind.PRESS || event.kind == MouseEventKind.RELEASE;
	switch (event.kind)
	{
		case PRESS:
			if (event.button != MouseButton.LEFT) return false;
			if (self.editing) return true;
			self.drag_start_value = self.value;
			self.drag.press(event.pos, MouseButton.LEFT);
			return true;
		case MOVE:
			if (self.editing || !self.drag.active()) return false;
			(void)self.drag.move(event.pos);
			if (self.drag.state != DragState.DRAGGING) return true;

			float dx = event.pos.x - self.drag.start.x;
			float speed = self.speed > 0.0f
				? self.speed
				: (self.bounded() ? (self.max - self.min) / 200.0f : 0.01f);
			if (event.mods.shift) speed *= 0.1f;

			float next = self.drag_start_value + dx * speed;
			if (event.mods.ctrl)
			{
				float snap = self.step > 0.0f ? self.step : 1.0f;
				next = self.snap_value(next, snap);
			}
			else if (self.step > 0.0f)
			{
				next = self.snap_value(next, self.step);
			}
			else
			{
				next = self.clamp_value(next);
			}

			if (next != self.value)
			{
				self.value = next;
				elem.request_paint();
				if (self.on_change) self.on_change(elem.ui, self.value);
				if (self.on_change_elem) self.on_change_elem(elem, self.value);
			}
			return true;
		case RELEASE:
			if (event.button != MouseButton.LEFT) return false;
			if (self.editing) return true;
			DragState end = self.drag.release();
			if (end == DragState.PENDING)
			{
				self.enter_edit(elem);
			}
			else if (end == DragState.DRAGGING)
			{
				if (self.value != self.drag_start_value)
				{
					if (self.on_commit) self.on_commit(elem.ui, self.value);
					if (self.on_commit_elem) self.on_commit_elem(elem, self.value);
				}
				elem.set_cursor(self.hovered ? Cursor.RESIZE_H : Cursor.DEFAULT);
				elem.request_paint();
			}
			return end != DragState.IDLE;
		default:
			return false;
	}
}

<*
 Handles numeric text editing keys and Esc cancellation during drag scrubs.

 @param elem : `The element this widget is attached to.`
 @param event : `The key edge event.`
 @return `True when the event was consumed.`
*>
fn bool DragFloat.on_key(&self, Element* elem, KeyEvent event) @dynamic
{
	if (self.disabled) return false;
	if (!self.editing)
	{
		if (event.down && event.key == Key.ESCAPE && self.drag.cancel())
		{
			bool changed = self.value != self.drag_start_value;
			self.value = self.drag_start_value;
			elem.set_cursor(self.hovered ? Cursor.RESIZE_H : Cursor.DEFAULT);
			elem.request_paint();
			if (changed)
			{
				if (self.on_change) self.on_change(elem.ui, self.value);
				if (self.on_change_elem) self.on_change_elem(elem, self.value);
			}
			return true;
		}
		if (event.down && (event.key == Key.RETURN || event.key == Key.KP_RETURN))
		{
			self.enter_edit(elem);
			return true;
		}
		if (event.down && (event.key == Key.LEFT_ARROW || event.key == Key.RIGHT_ARROW))
		{
			float dir = event.key == Key.RIGHT_ARROW ? 1.0f : -1.0f;
			float delta = self.step > 0.0f ? self.step : (self.speed > 0.0f ? self.speed : 0.1f);
			if (elem.ui.input.modifiers().shift) delta *= 0.1f;
			float next = self.clamp_value(self.value + dir * delta);
			if (next != self.value)
			{
				self.value = next;
				elem.request_paint();
				if (self.on_change) self.on_change(elem.ui, next);
				if (self.on_change_elem) self.on_change_elem(elem, next);
				if (self.on_commit) self.on_commit(elem.ui, next);
				if (self.on_commit_elem) self.on_commit_elem(elem, next);
			}
			return true;
		}
		return false;
	}

	if (!event.down) return event.key != Key.TAB;
	Modifiers mods = elem.ui.input.modifiers();
	switch (event.key)
	{
		case RETURN:
		case KP_RETURN:
			self.commit_edit(elem);
			return true;
		case ESCAPE:
			self.cancel_edit(elem);
			return true;
		case TAB:
			self.commit_edit(elem);
			return false;
		case BACKSPACE:
			if (self.anchor != self.caret)
			{
				self.replace_range(self.anchor, self.caret, "");
			}
			else if (self.caret > 0)
			{
				self.replace_range(self.caret - 1, self.caret, "");
			}
			elem.request_paint();
			return true;
		case DELETE:
			if (self.anchor != self.caret)
			{
				self.replace_range(self.anchor, self.caret, "");
			}
			else if (self.caret < self.edit_len)
			{
				self.replace_range(self.caret, self.caret + 1, "");
			}
			elem.request_paint();
			return true;
		case LEFT_ARROW:
			if (self.caret > 0) self.caret--;
			if (!mods.shift) self.anchor = self.caret;
			elem.request_paint();
			return true;
		case RIGHT_ARROW:
			if (self.caret < self.edit_len) self.caret++;
			if (!mods.shift) self.anchor = self.caret;
			elem.request_paint();
			return true;
		case HOME:
			self.caret = 0;
			if (!mods.shift) self.anchor = self.caret;
			elem.request_paint();
			return true;
		case END:
			self.caret = self.edit_len;
			if (!mods.shift) self.anchor = self.caret;
			elem.request_paint();
			return true;
		case A:
			if (mods.ctrl)
			{
				self.anchor = 0;
				self.caret = self.edit_len;
				elem.request_paint();
			}
			return true;
		case C:
			if (mods.ctrl && self.anchor != self.caret)
			{
				usz lo = math::min(self.anchor, self.caret);
				usz hi = math::max(self.anchor, self.caret);
				elem.ui.clipboard_write((String)self.edit_buf[lo..hi - 1]);
			}
			return true;
		case V:
			if (mods.ctrl)
			{
				String pasted = elem.ui.clipboard_read(tmem);
				self.insert_filtered(pasted);
				elem.request_paint();
			}
			return true;
		default:
			return true;
	}
}

<*
 Inserts typed numeric characters while editing and commits on focus loss.

 @param elem : `The element this widget is attached to.`
 @param dt : `Seconds elapsed since the previous frame.`
*>
fn void DragFloat.update(&self, Element* elem, float dt) @dynamic
{
	if (!self.editing) return;
	if (elem.ui.focused != elem)
	{
		self.commit_edit(elem);
		return;
	}
	if (elem.ui.input.text.len > 0)
	{
		self.insert_filtered(elem.ui.input.text);
		elem.request_paint();
	}
}
