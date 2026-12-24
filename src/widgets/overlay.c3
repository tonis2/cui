<*
 Z-layered overlay container (`OverlayStack`/`OverlayItem`) and non-blocking
 transient notification stack (`ToastStack`).
*>
module cui::widgets;
import cui;
import cui::icons;
import std::collections::list;
import std::math;

<*
 Paint and hit-test ordering tiers inside an `OverlayStack`.
*>
enum OverlayLayer : char
{
	BASE,
	HUD,
	WINDOW,
	MODAL,
	TOAST,
}

<*
 Layer wrapper placed inside an `OverlayStack`. By default pointer events pass
 straight through empty areas to lower layers; set `blocks_pointer` for modal
 scrims or blocking overlays.
*>
struct OverlayItem (Widget)
{
	OverlayLayer layer;
	bool blocks_pointer;
}

fn void OverlayItem.mount(&self, Element* elem) @dynamic
{
	elem.ignores_pointer = !self.blocks_pointer;
}

<*
 Fills the offered overlay box and lays out children loosely inside it.

 @param elem : `The element this widget is attached to.`
 @param constraints : `The size range offered by the parent.`
 @return `The offered maximum size.`
*>
fn Vec2 OverlayItem.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	elem.ignores_pointer = !self.blocks_pointer;
	elem.layout_children(cui::loose(constraints.max));
	return constraints.max;
}

fn bool OverlayItem.on_mouse(&self, Element* elem, MouseEvent event) @dynamic
{
	return self.blocks_pointer && event.kind != MouseEventKind.MOVE;
}

fn OverlayLayer overlay_layer_of(Element* child) @local
{
	if (child.is_widget(OverlayItem)) return child.widget_as(OverlayItem).layer;
	return OverlayLayer.BASE;
}

<*
 Container that stably sorts children by `OverlayLayer` before laying them out
 over the same bounding box (plain children default to `OverlayLayer.BASE`).
*>
struct OverlayStack (Widget)
{
	Vec2 size; // per axis: 0 = fill available space
}

<*
 Stably orders children by `OverlayLayer` and lays each out loosely.

 @param elem : `The element this widget is attached to.`
 @param constraints : `The size range offered by the parent.`
 @return `The resolved overlay stack size.`
*>
fn Vec2 OverlayStack.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	sz n = elem.children.len();
	for (sz i = 1; i < n; i++)
	{
		Element* key = elem.children[i];
		int key_layer = overlay_layer_of(key).ordinal;
		sz j = i;
		while (j > 0 && overlay_layer_of(elem.children[j - 1]).ordinal > key_layer)
		{
			elem.children[j] = elem.children[j - 1];
			j--;
		}
		elem.children[j] = key;
	}

	Vec2 own = constraints.fill(self.size);
	elem.layout_children(cui::loose(own));
	return own;
}

// ---------------------------------------------------------------------------

<*
 Corner where a `ToastStack` anchors its notification tray.
*>
enum ToastCorner : char
{
	BOTTOM_RIGHT,
	TOP_RIGHT,
	BOTTOM_LEFT,
	TOP_LEFT,
}

<*
 Semantic severity tint for a toast notification.
*>
enum ToastKind : char
{
	INFO,
	SUCCESS,
	WARNING,
	ERROR,
}

<*
 Visual style for `ToastStack`. A zero `width` selects the active `Theme` or
 `DEFAULT_TOAST_STYLE` wholesale.
*>
struct ToastStyle
{
	Color background;
	Color border;
	Color text;
	Color muted;
	Color info;
	Color success;
	Color warning;
	Color error;
	Color shadow;
	float shadow_blur;
	Vec4 border_radius;
	FontId font;
	float title_size;
	float message_size;
	float width; // 0 = resolve from Theme or DEFAULT_TOAST_STYLE
	float pad_x;
	float pad_y;
	float gap;
	float accent_width;
	float default_duration;
}

const ToastStyle DEFAULT_TOAST_STYLE = {
	.background = { 0.16, 0.17, 0.22, 0.96 },
	.border = { 0.28, 0.30, 0.38, 1.0 },
	.text = { 0.92, 0.93, 0.95, 1.0 },
	.muted = { 0.62, 0.65, 0.72, 1.0 },
	.info = { 0.28, 0.56, 0.92, 1.0 },
	.success = { 0.36, 0.72, 0.45, 1.0 },
	.warning = { 0.95, 0.68, 0.22, 1.0 },
	.error = { 0.95, 0.42, 0.42, 1.0 },
	.shadow = { 0.0, 0.0, 0.0, 0.42 },
	.shadow_blur = 10.0,
	.border_radius = { 6.0, 6.0, 6.0, 6.0 },
	.title_size = 13.0,
	.message_size = 12.0,
	.width = 300.0,
	.pad_x = 12.0,
	.pad_y = 9.0,
	.gap = 8.0,
	.accent_width = 4.0,
	.default_duration = 4.0,
};

<*
 Returns this style when `width > 0`, otherwise `DEFAULT_TOAST_STYLE`.
*>
fn ToastStyle ToastStyle.resolved(self)
{
	return self.width > 0.0f ? self : DEFAULT_TOAST_STYLE;
}

<*
 Returns this style when `width > 0`, otherwise the watched `Theme` style or
 `DEFAULT_TOAST_STYLE`.

 @param elem : `The element querying the style.`
*>
fn ToastStyle ToastStyle.resolved_for(self, Element* elem)
{
	if (self.width > 0.0f) return self;
	if (try theme = theme_of(elem)) return theme.toast_style();
	return DEFAULT_TOAST_STYLE;
}

<*
 One queued notification entry owned by `ToastStack`.
*>
struct ToastEntry
{
	uint id;
	String title; // owned on mem; "" never freed
	String message; // owned on mem; "" never freed
	ToastKind kind;
	float duration;
	float elapsed;
	bool sticky;
}

const float TOAST_FADE_SEC @local = 0.25f;

fn Color toast_with_alpha(Color c, float factor) @local
{
	Vec4 v = (Vec4)c;
	return { v.x, v.y, v.z, v.w * factor };
}

fn Color toast_accent(ToastStyle s, ToastKind kind) @local
{
	switch (kind)
	{
		case INFO: return s.info;
		case SUCCESS: return s.success;
		case WARNING: return s.warning;
		case ERROR: return s.error;
	}
}

fn void free_toast_entry(ToastEntry* entry) @local
{
	if (entry.title.len > 0) entry.title.free(mem);
	if (entry.message.len > 0) entry.message.free(mem);
	entry.title = "";
	entry.message = "";
}

fn float toast_card_height(Ui* ui, ToastStyle s, ToastEntry entry) @local
{
	float text_w = math::max(s.width - s.accent_width - 2.0f * s.pad_x - 16.0f, 20.0f);
	Vec2 title_sz = ui.text.measure_box(s.font, entry.title, s.title_size, text_w, TextOverflow.WRAP);
	float h = s.pad_y * 2.0f + title_sz.y;
	if (entry.message.len > 0)
	{
		Vec2 msg_sz = ui.text.measure_box(s.font, entry.message, s.message_size, text_w, TextOverflow.WRAP);
		h += 3.0f + msg_sz.y;
	}
	if (!entry.sticky) h += 3.0f;
	return h;
}

<*
 Internal child that paints and hit-tests only the tight tray bounding box so
 empty screen space around the `ToastStack` stays completely transparent.
*>
struct ToastTray (Widget)
{
	Element* host;
}

fn int ToastTray.slot_at(&self, Vec2 pos)
{
	if (self.host == null) return -1;
	ToastStack* stack = self.host.widget_as(ToastStack);
	ToastStyle s = stack.style.resolved_for(self.host);
	usz vis = stack.visible_count();
	if (vis == 0 || pos.x < 0.0f || pos.x >= s.width) return -1;

	float y = 0.0f;
	for (sz i = 0; i < (sz)vis; i++)
	{
		float ch = toast_card_height(self.host.ui, s, stack.entries[i]);
		if (pos.y >= y && pos.y < y + ch) return (int)i;
		y += ch + s.gap;
	}
	return -1;
}

fn void ToastTray.paint(&self, Element* elem, Painter* painter) @dynamic
{
	if (self.host == null) return;
	ToastStack* stack = self.host.widget_as(ToastStack);
	ToastStyle s = stack.style.resolved_for(self.host);
	usz vis = stack.visible_count();
	if (vis == 0) return;

	float y = 0.0f;
	for (sz i = 0; i < (sz)vis; i++)
	{
		ToastEntry entry = stack.entries[i];
		float ch = toast_card_height(elem.ui, s, entry);
		float rem = entry.sticky ? entry.duration : math::max(entry.duration - entry.elapsed, 0.0f);
		float fade = (!entry.sticky && rem < TOAST_FADE_SEC) ? math::clamp(rem / TOAST_FADE_SEC, 0.0f, 1.0f) : 1.0f;
		Color accent = toast_accent(s, entry.kind);

		if (s.shadow_blur > 0.0f)
		{
			painter.rect_shadow({ 0.0f, y }, { s.width, ch }, s.shadow_blur, toast_with_alpha(s.shadow, fade), s.border_radius);
		}
		painter.rect(
			{ 0.0f, y },
			{ s.width, ch },
			{
				.color = toast_with_alpha(s.background, fade),
				.border_color = toast_with_alpha(s.border, fade),
				.border_width = 1.0f,
				.border_radius = s.border_radius,
			}
		);
		painter.rect(
			{ 0.0f, y },
			{ math::min(s.accent_width, s.width), ch },
			{
				.color = toast_with_alpha(accent, fade),
				.border_radius = { s.border_radius.x, 0.0f, 0.0f, s.border_radius.w },
			}
		);

		float tx = s.accent_width + s.pad_x;
		float text_w = math::max(s.width - tx - s.pad_x - 16.0f, 20.0f);
		Vec2 title_sz = painter.text_box(
			{ tx, y + s.pad_y },
			entry.title,
			{ .font = s.font, .size = s.title_size, .color = toast_with_alpha(s.text, fade) },
			text_w,
			TextOverflow.WRAP
		);
		if (entry.message.len > 0)
		{
			painter.text_box(
				{ tx, y + s.pad_y + title_sz.y + 3.0f },
				entry.message,
				{ .font = s.font, .size = s.message_size, .color = toast_with_alpha(s.muted, fade) },
				text_w,
				TextOverflow.WRAP
			);
		}
		if (stack.hovered_slot == (int)i + 1)
		{
			painter.icon({ s.width - s.pad_x - 4.0f, y + s.pad_y + 6.0f }, 10.0f, icons::CLOSE, toast_with_alpha(s.muted, fade));
		}
		if (!entry.sticky && entry.duration > 0.0f)
		{
			float frac = math::clamp(rem / entry.duration, 0.0f, 1.0f);
			float bar_x = s.accent_width;
			float bar_w = math::max(s.width - bar_x, 0.0f) * frac;
			if (bar_w > 0.0f)
			{
				painter.rect({ bar_x, y + ch - 2.0f }, { bar_w, 2.0f }, { .color = toast_with_alpha(accent, fade) });
			}
		}
		y += ch + s.gap;
	}
}

fn void ToastTray.on_hover(&self, Element* elem, bool entered) @dynamic
{
	if (self.host == null) return;
	ToastStack* stack = self.host.widget_as(ToastStack);
	if (!entered && stack.hovered_slot != 0)
	{
		stack.hovered_slot = 0;
		elem.set_cursor(Cursor.DEFAULT);
		elem.request_paint();
	}
}

fn bool ToastTray.on_mouse(&self, Element* elem, MouseEvent event) @dynamic
{
	if (self.host == null) return false;
	ToastStack* stack = self.host.widget_as(ToastStack);
	switch (event.kind)
	{
		case MOVE:
			int slot = self.slot_at(event.pos);
			int want = slot < 0 ? 0 : slot + 1;
			if (want != stack.hovered_slot)
			{
				stack.hovered_slot = want;
				elem.set_cursor(slot >= 0 ? Cursor.POINTING_HAND : Cursor.DEFAULT);
				elem.request_paint();
			}
			return false;
		case PRESS:
			if (event.button != MouseButton.LEFT) return false;
			return self.slot_at(event.pos) >= 0;
		case RELEASE:
			if (event.button != MouseButton.LEFT) return false;
			int slot = self.slot_at(event.pos);
			if (slot < 0) return false;
			uint id = stack.entries[(sz)slot].id;
			(void)stack.dismiss(self.host, id);
			return true;
		default:
			return false;
	}
}

<*
 Corner-anchored stack of transient notification cards. Empty space passes
 pointer events straight through to the app underneath.
*>
struct ToastStack (Widget)
{
	ToastCorner corner;
	Vec2 margin; // {0,0} uses {16,16}
	usz max_visible; // 0 = 5
	bool no_pause_on_hover;
	ToastStyle style;

	List{ToastEntry} entries;
	uint next_id;
	int hovered_slot; // visible index + 1; 0 = none
}

fn void ToastStack.ensure_entries(&self)
{
	if (!self.entries.allocator) self.entries.init(mem, 0);
}

fn usz ToastStack.visible_count(&self)
{
	usz cap = self.max_visible > 0 ? self.max_visible : 5;
	usz n = (usz)self.entries.len();
	return n < cap ? n : cap;
}

<*
 Number of queued toast notifications (including any beyond `max_visible`).
*>
fn usz ToastStack.count(&self) => (usz)self.entries.len();

<*
 Queues a new toast notification, copying `title` and `message` onto the heap.

 @param elem : `The ToastStack element.`
 @param title : `Headline text (copied; safe to pass temp strings).`
 @param message : `Optional wrapped detail text (copied).`
 @param kind : `Accent severity.`
 @param duration : `Lifetime in seconds (<= 0 uses style.default_duration).`
 @param sticky : `True to keep until dismissed manually.`
 @return `Assigned toast id.`
*>
fn uint ToastStack.push(
	&self,
	Element* elem,
	String title,
	String message = "",
	ToastKind kind = ToastKind.INFO,
	float duration = 0.0f,
	bool sticky = false
)
{
	self.ensure_entries();
	ToastStyle s = self.style.resolved_for(elem);
	float dur = duration > 0.0f ? duration : (s.default_duration > 0.0f ? s.default_duration : 4.0f);
	self.next_id++;
	uint id = self.next_id;
	self.entries.push(
		{
			.id = id,
			.title = title.len > 0 ? title.copy(mem) : "",
			.message = message.len > 0 ? message.copy(mem) : "",
			.kind = kind,
			.duration = dur,
			.sticky = sticky,
		}
	);
	elem.request_layout();
	if (elem.children.len() > 0) elem.children[0].request_paint();
	elem.ui.request_frame();
	return id;
}

<*
 Dismisses and frees the toast with `id`.

 @param elem : `The ToastStack element.`
 @param id : `Toast id returned by push.`
 @return `True if a matching toast was removed.`
*>
fn bool ToastStack.dismiss(&self, Element* elem, uint id)
{
	for (sz i = 0; i < self.entries.len(); i++)
	{
		if (self.entries[i].id != id) continue;
		free_toast_entry(&self.entries[i]);
		self.entries.remove_at(i);
		self.hovered_slot = 0;
		elem.request_layout();
		if (elem.children.len() > 0) elem.children[0].request_paint();
		return true;
	}
	return false;
}

<*
 Dismisses and frees every queued toast.

 @param elem : `The ToastStack element.`
*>
fn void ToastStack.clear(&self, Element* elem)
{
	foreach (&entry : self.entries) free_toast_entry(entry);
	self.entries.clear();
	self.hovered_slot = 0;
	elem.request_layout();
	if (elem.children.len() > 0) elem.children[0].request_paint();
}

fn void ToastStack.mount(&self, Element* elem) @dynamic
{
	elem.ignores_pointer = true;
}

<*
 Sizes and positions the internal `ToastTray` at the configured corner.

 @param elem : `The element this widget is attached to.`
 @param constraints : `The size range offered by the parent.`
 @return `The offered maximum size.`
*>
fn Vec2 ToastStack.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	elem.ignores_pointer = true;
	if (elem.children.len() == 0)
	{
		Element* tray = elem.ui.@node((ToastTray) { .host = elem });
		tray.parent = elem;
		elem.children.push(tray);
	}

	ToastStyle s = self.style.resolved_for(elem);
	usz vis = self.visible_count();
	Element* tray = elem.children[0];
	tray.ignores_pointer = vis == 0;

	Vec2 own = constraints.max;
	if (vis == 0)
	{
		elem.layout_child(0, cui::tight({ 0.0f, 0.0f }));
		elem.place_child(0, { 0.0f, 0.0f });
		return own;
	}

	float total_h = 0.0f;
	for (sz i = 0; i < (sz)vis; i++)
	{
		total_h += toast_card_height(elem.ui, s, self.entries[i]);
		if (i + 1 < (sz)vis) total_h += s.gap;
	}
	Vec2 tray_size = { s.width, total_h };
	elem.layout_child(0, cui::tight(tray_size));

	Vec2 margin = (self.margin.x <= 0.0f && self.margin.y <= 0.0f) ? (Vec2){ 16.0f, 16.0f } : self.margin;
	CrossAlign h = (self.corner == ToastCorner.BOTTOM_LEFT || self.corner == ToastCorner.TOP_LEFT)
		? CrossAlign.START
		: CrossAlign.END;
	CrossAlign v = (self.corner == ToastCorner.TOP_LEFT || self.corner == ToastCorner.TOP_RIGHT)
		? CrossAlign.START
		: CrossAlign.END;
	elem.place_child(0, align_in(own, tray_size, h, v, margin));
	return own;
}

<*
 Advances visible toast timers, expires finished entries, and wakes on-demand
 loops only while unpaused timed toasts remain active.

 @param elem : `The element this widget is attached to.`
 @param dt : `Seconds elapsed since the previous frame.`
*>
fn void ToastStack.update(&self, Element* elem, float dt) @dynamic
{
	if (self.entries.len() == 0) return;

	usz vis = self.visible_count();
	bool any_expired = false;
	bool any_ticked = false;
	bool keep_awake = false;

	for (sz i = (sz)vis - 1; i >= 0; i--)
	{
		if (self.entries[i].sticky) continue;
		bool paused = !self.no_pause_on_hover && self.hovered_slot == (int)i + 1;
		if (paused) continue;
		self.entries[i].elapsed += dt;
		any_ticked = true;
		if (self.entries[i].elapsed >= self.entries[i].duration)
		{
			free_toast_entry(&self.entries[i]);
			self.entries.remove_at(i);
			any_expired = true;
		}
		else
		{
			keep_awake = true;
		}
	}

	if (any_expired)
	{
		self.hovered_slot = 0;
		elem.request_layout();
		if (elem.children.len() > 0) elem.children[0].request_paint();
		if (self.entries.len() > 0)
		{
			// Check whether remaining/newly revealed entries need continued ticks.
			usz next_vis = self.visible_count();
			for (sz i = 0; i < (sz)next_vis; i++)
			{
				if (!self.entries[i].sticky)
				{
					keep_awake = true;
					break;
				}
			}
		}
	}
	else if (any_ticked && elem.children.len() > 0)
	{
		elem.children[0].request_paint();
	}

	if (keep_awake) elem.ui.request_frame();
}

fn void ToastStack.unmount(&self, Element* elem) @dynamic
{
	foreach (&entry : self.entries) free_toast_entry(entry);
	self.entries.free();
}
