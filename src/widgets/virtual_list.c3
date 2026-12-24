<*
 Windowed O(visible) scrolling list supporting either lightweight custom row
 painting (`paint_row`) or pooled child widget subtrees (`build_row`).
*>
module cui::widgets;
import cui;
import std::collections::list;
import std::math;

<*
 Visual flags passed to `VirtualRowPainter` for the row currently being drawn.
*>
struct VirtualRowState
{
	bool hovered;
	bool selected;
	bool focused;
}

<*
 Builds a row element for `index` when using widget-windowed virtualization.
*>
alias VirtualRowBuilder = fn Element*(Ui* ui, usz index, any ctx);

<*
 Paints a single visible row directly into `painter`.
*>
alias VirtualRowPainter = fn void(Painter* painter, usz index, Vec2 pos, Vec2 size, VirtualRowState state, any ctx);

<*
 Visual style for `VirtualList`. A zero `row_height` selects the active `Theme`
 or `DEFAULT_VIRTUAL_LIST_STYLE` wholesale.
*>
struct VirtualListStyle
{
	Color background;
	Color border;
	Color row_hover;
	Color row_selected;
	Color row_alt;
	Color thumb;
	Color thumb_hover;
	float row_height; // 0 = resolve from Theme or DEFAULT_VIRTUAL_LIST_STYLE
	float scrollbar_width;
	float border_width;
	Vec4 border_radius;
}

const VirtualListStyle DEFAULT_VIRTUAL_LIST_STYLE = {
	.background = { 0.13, 0.14, 0.18, 1.0 },
	.border = { 0.28, 0.30, 0.38, 1.0 },
	.row_hover = { 0.22, 0.24, 0.31, 1.0 },
	.row_selected = { 0.95, 0.60, 0.20, 0.28 },
	.row_alt = { 1.0, 1.0, 1.0, 0.025 },
	.thumb = { 1.0, 1.0, 1.0, 0.32 },
	.thumb_hover = { 1.0, 1.0, 1.0, 0.55 },
	.row_height = 24.0,
	.scrollbar_width = 8.0,
	.border_width = 1.0,
	.border_radius = { 4.0, 4.0, 4.0, 4.0 },
};

<*
 Returns this style when `row_height > 0`, otherwise `DEFAULT_VIRTUAL_LIST_STYLE`.
*>
fn VirtualListStyle VirtualListStyle.resolved(self)
{
	return self.row_height > 0.0f ? self : DEFAULT_VIRTUAL_LIST_STYLE;
}

<*
 Returns this style when `row_height > 0`, otherwise the watched `Theme` style
 or `DEFAULT_VIRTUAL_LIST_STYLE`.

 @param elem : `The element querying the style.`
*>
fn VirtualListStyle VirtualListStyle.resolved_for(self, Element* elem)
{
	if (self.row_height > 0.0f) return self;
	if (try theme = theme_of(elem)) return theme.virtual_list_style();
	return DEFAULT_VIRTUAL_LIST_STYLE;
}

struct VirtualSlot @local
{
	usz index;
	Element* elem;
}

<*
 Fixed-row-height virtualized scrolling list that only paints or mounts rows
 near the viewport.
*>
struct VirtualList (Widget)
{
	usz item_count;
	float row_height; // > 0 overrides style.row_height
	usz overscan; // extra rows kept mounted above/below viewport; 0 = 2
	VirtualRowBuilder build_row;
	VirtualRowPainter paint_row;
	any ctx;
	bool has_selection;
	usz selected;
	OnIndex on_select;
	OnIndex on_activate;
	float scroll_offset;
	float step; // px per wheel unit; 0 = row_height * 2
	Vec2 size; // per axis: 0 = fill available space
	VirtualListStyle style;

	List{VirtualSlot} slots;
	usz mounted_first;
	usz mounted_last;
	bool needs_rebuild;
	int hovered_row; // index + 1; 0 = none
	bool thumb_hovered;
	bool thumb_dragging;
	float drag_start_y;
	float drag_start_scroll;
}

fn float VirtualList.resolved_row_height(&self, VirtualListStyle s)
{
	return self.row_height > 0.0f ? self.row_height : s.row_height;
}

fn usz VirtualList.resolved_overscan(&self) => self.overscan > 0 ? self.overscan : 2;

fn float VirtualList.content_height(&self, VirtualListStyle s)
{
	return (float)self.item_count * self.resolved_row_height(s);
}

fn float VirtualList.max_scroll(&self, Element* elem, VirtualListStyle s)
{
	return math::max(self.content_height(s) - elem.size.y, 0.0f);
}

fn void VirtualList.visible_range(&self, Element* elem, VirtualListStyle s, usz* first, usz* last, usz pad = 0)
{
	if (self.item_count == 0 || elem.size.y <= 0.0f)
	{
		*first = 0;
		*last = 0;
		return;
	}
	float rh = self.resolved_row_height(s);
	int raw_first = (int)(self.scroll_offset / rh) - (int)pad;
	int raw_last = (int)math::ceil((self.scroll_offset + elem.size.y) / rh) + (int)pad;
	if (raw_first < 0) raw_first = 0;
	if (raw_last < raw_first) raw_last = raw_first;
	if ((usz)raw_first > self.item_count) raw_first = (int)self.item_count;
	if ((usz)raw_last > self.item_count) raw_last = (int)self.item_count;
	*first = (usz)raw_first;
	*last = (usz)raw_last;
}

fn bool VirtualList.thumb_rect(&self, Element* elem, VirtualListStyle s, Vec2* out_pos, Vec2* out_size)
{
	float content_h = self.content_height(s);
	if (content_h <= elem.size.y || elem.size.y <= 0.0f) return false;
	float track = math::max(elem.size.y - 4.0f, 0.0f);
	float th = math::clamp(track * (elem.size.y / content_h), 24.0f, track);
	float travel = math::max(track - th, 0.0f);
	float max_s = content_h - elem.size.y;
	float ty = 2.0f + (max_s > 0.0f ? travel * (self.scroll_offset / max_s) : 0.0f);
	*out_pos = { elem.size.x - s.scrollbar_width + 1.0f, ty };
	*out_size = { math::max(s.scrollbar_width - 2.0f, 2.0f), th };
	return true;
}

fn bool VirtualList.in_scrollbar(&self, Element* elem, VirtualListStyle s, Vec2 pos)
{
	return self.content_height(s) > elem.size.y && pos.x >= elem.size.x - s.scrollbar_width;
}

fn void VirtualList.clear_slots(&self, Element* elem)
{
	for (sz i = self.slots.len() - 1; i >= 0; i--)
	{
		Element* row_elem = self.slots[i].elem;
		elem.children.remove_at(i);
		row_elem.parent = null;
		elem.ui.release(row_elem);
		self.slots.remove_at(i);
	}
	self.mounted_first = 0;
	self.mounted_last = 0;
}

fn void VirtualList.sync_window(&self, Element* elem, usz first, usz last)
{
	if (!self.slots.allocator) self.slots.init(mem, 0);
	if (self.needs_rebuild)
	{
		self.clear_slots(elem);
		self.needs_rebuild = false;
	}

	// Remove slots outside [first, last), keeping slots[] and elem.children[] in lockstep.
	for (sz i = self.slots.len() - 1; i >= 0; i--)
	{
		usz idx = self.slots[i].index;
		if (idx >= first && idx < last) continue;
		Element* row_elem = self.slots[i].elem;
		elem.children.remove_at(i);
		row_elem.parent = null;
		elem.ui.release(row_elem);
		self.slots.remove_at(i);
	}

	// Mount missing indices in [first, last) and materialize composite row subtrees immediately.
	for (usz idx = first; idx < last; idx++)
	{
		bool found = false;
		foreach (slot : self.slots)
		{
			if (slot.index == idx)
			{
				found = true;
				break;
			}
		}
		if (found) continue;
		Element* row_elem = self.build_row(elem.ui, idx, self.ctx);
		row_elem.parent = elem;
		elem.children.push(row_elem);
		self.slots.push({ .index = idx, .elem = row_elem });
		if (row_elem.dirty.build) elem.ui.build_element(row_elem);
	}
	self.mounted_first = first;
	self.mounted_last = last;
}

<*
 Scrolls to `offset` (clamped to valid bounds), reusing mounted row widgets
 when the visible range stays within the overscan window.

 @param elem : `The VirtualList element.`
 @param offset : `Requested vertical scroll offset in pixels.`
*>
fn void VirtualList.set_scroll(&self, Element* elem, float offset)
{
	VirtualListStyle s = self.style.resolved_for(elem);
	float next = math::clamp(offset, 0.0f, self.max_scroll(elem, s));
	if (next == self.scroll_offset) return;
	self.scroll_offset = next;

	if (self.build_row != null)
	{
		usz vis_first;
		usz vis_last;
		self.visible_range(elem, s, &vis_first, &vis_last, 0);
		if (vis_first < self.mounted_first || vis_last > self.mounted_last || (self.item_count > 0 && self.slots.len() == 0))
		{
			elem.request_layout();
		}
		else
		{
			float rh = self.resolved_row_height(s);
			foreach (slot : self.slots)
			{
				slot.elem.set_offset({ 0.0f, (float)slot.index * rh - self.scroll_offset });
			}
			elem.request_paint();
		}
	}
	else
	{
		elem.request_paint();
	}
}

<*
 Scrolls minimally so row `index` is visible inside the viewport.

 @param elem : `The VirtualList element.`
 @param index : `Zero-based item index.`
*>
fn void VirtualList.scroll_to(&self, Element* elem, usz index)
{
	if (index >= self.item_count) return;
	VirtualListStyle s = self.style.resolved_for(elem);
	float rh = self.resolved_row_height(s);
	float top = (float)index * rh;
	float bottom = top + rh;
	if (top < self.scroll_offset)
	{
		self.set_scroll(elem, top);
	}
	else if (bottom > self.scroll_offset + elem.size.y)
	{
		self.set_scroll(elem, bottom - elem.size.y);
	}
}

<*
 Selects row `index`, repaints, and optionally triggers `on_select`.

 @param elem : `The VirtualList element.`
 @param index : `Zero-based item index.`
 @param notify : `True to invoke on_select when set.`
*>
fn void VirtualList.select(&self, Element* elem, usz index, bool notify = true)
{
	if (index >= self.item_count) return;
	self.has_selection = true;
	self.selected = index;
	self.scroll_to(elem, index);
	elem.request_paint();
	if (notify && self.on_select) self.on_select(elem.ui, index);
}

<*
 Clears the current selection.

 @param elem : `The VirtualList element.`
*>
fn void VirtualList.clear_selection(&self, Element* elem)
{
	if (!self.has_selection) return;
	self.has_selection = false;
	elem.request_paint();
}

<*
 Forces all mounted `build_row` widget slots to rebuild on the next layout pass.

 @param elem : `The VirtualList element.`
*>
fn void VirtualList.invalidate_rows(&self, Element* elem)
{
	self.needs_rebuild = true;
	elem.request_layout();
	elem.request_paint();
}

fn int VirtualList.row_at(&self, Element* elem, VirtualListStyle s, Vec2 pos)
{
	if (pos.x < 0.0f || pos.y < 0.0f || pos.y >= elem.size.y) return -1;
	float content_w = self.content_height(s) > elem.size.y ? elem.size.x - s.scrollbar_width : elem.size.x;
	if (pos.x >= content_w) return -1;
	float rh = self.resolved_row_height(s);
	int row = (int)((pos.y + self.scroll_offset) / rh);
	return (row >= 0 && (usz)row < self.item_count) ? row : -1;
}

fn void VirtualList.mount(&self, Element* elem) @dynamic
{
	elem.focusable = true;
}

<*
 Computes the visible window, syncs pooled row widgets when `build_row` is set,
 and positions each mounted slot.

 @param elem : `The element this widget is attached to.`
 @param constraints : `The size range offered by the parent.`
 @return `The resolved viewport size.`
*>
fn Vec2 VirtualList.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	VirtualListStyle s = self.style.resolved_for(elem);
	elem.clips = true;
	elem.clip_radii = s.border_radius;

	Vec2 viewport = constraints.fill(self.size);
	float content_h = self.content_height(s);
	float max_s = math::max(content_h - viewport.y, 0.0f);
	self.scroll_offset = math::clamp(self.scroll_offset, 0.0f, max_s);

	if (self.build_row != null)
	{
		float rh = self.resolved_row_height(s);
		usz pad = self.resolved_overscan();
		usz first = 0;
		usz last = 0;
		if (self.item_count > 0 && viewport.y > 0.0f)
		{
			int raw_first = (int)(self.scroll_offset / rh) - (int)pad;
			int raw_last = (int)math::ceil((self.scroll_offset + viewport.y) / rh) + (int)pad;
			if (raw_first < 0) raw_first = 0;
			if (raw_last < raw_first) raw_last = raw_first;
			if ((usz)raw_first > self.item_count) raw_first = (int)self.item_count;
			if ((usz)raw_last > self.item_count) raw_last = (int)self.item_count;
			first = (usz)raw_first;
			last = (usz)raw_last;
		}

		self.sync_window(elem, first, last);
		float content_w = content_h > viewport.y ? math::max(viewport.x - s.scrollbar_width, 0.0f) : viewport.x;
		for (sz i = 0; i < self.slots.len(); i++)
		{
			elem.layout_child(i, cui::tight({ content_w, rh }));
			elem.place_child(i, { 0.0f, (float)self.slots[i].index * rh - self.scroll_offset });
		}
	}
	return viewport;
}

<*
 Paints background, visible rows (in `paint_row` mode), scrollbar thumb, border,
 and focus ring.

 @param elem : `The element this widget is attached to.`
 @param painter : `The painter collecting this element's drawings.`
*>
fn void VirtualList.paint(&self, Element* elem, Painter* painter) @dynamic
{
	VirtualListStyle s = self.style.resolved_for(elem);
	if (elem.size.x <= 0.0f || elem.size.y <= 0.0f) return;

	painter.rect({ 0.0f, 0.0f }, elem.size, { .color = s.background, .border_radius = s.border_radius });

	bool has_bar = self.content_height(s) > elem.size.y;
	float content_w = has_bar ? math::max(elem.size.x - s.scrollbar_width, 0.0f) : elem.size.x;
	float rh = self.resolved_row_height(s);

	if (self.paint_row != null)
	{
		usz first;
		usz last;
		self.visible_range(elem, s, &first, &last, 0);
		for (usz i = first; i < last; i++)
		{
			float y = (float)i * rh - self.scroll_offset;
			bool selected = self.has_selection && i == self.selected;
			bool hovered = self.hovered_row == (int)i + 1;
			if (selected)
			{
				painter.rect({ 0.0f, y }, { content_w, rh }, { .color = s.row_selected });
			}
			else if (hovered)
			{
				painter.rect({ 0.0f, y }, { content_w, rh }, { .color = s.row_hover });
			}
			else if ((i & 1) == 1 && ((Vec4)s.row_alt).w > 0.0f)
			{
				painter.rect({ 0.0f, y }, { content_w, rh }, { .color = s.row_alt });
			}
			VirtualRowState state = {
				.hovered = hovered,
				.selected = selected,
				.focused = elem.is_focused() && selected,
			};
			self.paint_row(painter, i, { 0.0f, y }, { content_w, rh }, state, self.ctx);
		}
	}

	Vec2 thumb_pos;
	Vec2 thumb_size;
	if (self.thumb_rect(elem, s, &thumb_pos, &thumb_size))
	{
		float r = thumb_size.x * 0.5f;
		Color tc = (self.thumb_hovered || self.thumb_dragging) ? s.thumb_hover : s.thumb;
		painter.rect(thumb_pos, thumb_size, { .color = tc, .border_radius = { r, r, r, r } });
	}

	if (s.border_width > 0.0f)
	{
		painter.rect(
			{ 0.0f, 0.0f },
			elem.size,
			{ .border_color = s.border, .border_width = s.border_width, .border_radius = s.border_radius }
		);
	}
	paint_focus_ring(elem, painter, s.border_radius);
}

fn void VirtualList.on_hover(&self, Element* elem, bool entered) @dynamic
{
	if (!entered && !self.thumb_dragging)
	{
		if (self.hovered_row != 0 || self.thumb_hovered)
		{
			self.hovered_row = 0;
			self.thumb_hovered = false;
			elem.set_cursor(Cursor.DEFAULT);
			elem.request_paint();
		}
	}
}

fn bool VirtualList.on_mouse(&self, Element* elem, MouseEvent event) @dynamic
{
	VirtualListStyle s = self.style.resolved_for(elem);
	switch (event.kind)
	{
		case SCROLL:
			float step = self.step > 0.0f ? self.step : self.resolved_row_height(s) * 2.0f;
			float max_s = self.max_scroll(elem, s);
			float next = math::clamp(self.scroll_offset - event.scroll * step, 0.0f, max_s);
			if (next == self.scroll_offset) return false;
			self.set_scroll(elem, next);
			return true;
		case MOVE:
			if (self.thumb_dragging)
			{
				Vec2 tp;
				Vec2 ts;
				if (!self.thumb_rect(elem, s, &tp, &ts)) return true;
				float travel = math::max(elem.size.y - 4.0f - ts.y, 0.0f);
				if (travel <= 0.0f) return true;
				float delta = event.absolute.y - self.drag_start_y;
				float max_s = self.max_scroll(elem, s);
				self.set_scroll(elem, self.drag_start_scroll + (delta / travel) * max_s);
				return true;
			}
			bool on_bar = self.in_scrollbar(elem, s, event.pos);
			int row = on_bar ? -1 : self.row_at(elem, s, event.pos);
			int want_row = row < 0 ? 0 : row + 1;
			if (on_bar != self.thumb_hovered || want_row != self.hovered_row)
			{
				self.thumb_hovered = on_bar;
				self.hovered_row = want_row;
				elem.set_cursor(on_bar ? Cursor.POINTING_HAND : Cursor.DEFAULT);
				elem.request_paint();
			}
			return false;
		case PRESS:
			if (event.button != MouseButton.LEFT) return false;
			if (self.in_scrollbar(elem, s, event.pos))
			{
				self.thumb_dragging = true;
				self.drag_start_y = event.absolute.y;
				self.drag_start_scroll = self.scroll_offset;
				elem.request_paint();
				return true;
			}
			int row = self.row_at(elem, s, event.pos);
			if (row < 0) return true;
			self.select(elem, (usz)row, true);
			if (event.clicks >= 2 && self.on_activate) self.on_activate(elem.ui, (usz)row);
			return true;
		case RELEASE:
			if (event.button != MouseButton.LEFT || !self.thumb_dragging) return false;
			self.thumb_dragging = false;
			self.thumb_hovered = self.in_scrollbar(elem, s, event.pos);
			elem.request_paint();
			return true;
	}
}

fn bool VirtualList.on_key(&self, Element* elem, KeyEvent event) @dynamic
{
	if (!event.down || self.item_count == 0) return false;
	VirtualListStyle s = self.style.resolved_for(elem);
	usz page = math::max((usz)(elem.size.y / self.resolved_row_height(s)), (usz)1);
	usz cur = self.has_selection && self.selected < self.item_count ? self.selected : 0;

	switch (event.key)
	{
		case UP_ARROW:
			usz next = (!self.has_selection) ? 0 : (cur > 0 ? cur - 1 : 0);
			self.select(elem, next, true);
			return true;
		case DOWN_ARROW:
			usz next = (!self.has_selection) ? 0 : (cur + 1 < self.item_count ? cur + 1 : self.item_count - 1);
			self.select(elem, next, true);
			return true;
		case PAGE_UP:
			usz next = cur > page ? cur - page : 0;
			self.select(elem, next, true);
			return true;
		case PAGE_DOWN:
			usz next = (cur + page < self.item_count) ? cur + page : self.item_count - 1;
			self.select(elem, next, true);
			return true;
		case HOME:
			self.select(elem, 0, true);
			return true;
		case END:
			self.select(elem, self.item_count - 1, true);
			return true;
		case RETURN:
		case KP_RETURN:
		case SPACE:
			if (self.has_selection && self.selected < self.item_count && self.on_activate)
			{
				self.on_activate(elem.ui, self.selected);
				return true;
			}
			return false;
		default:
			return false;
	}
}

fn void VirtualList.unmount(&self, Element* elem) @dynamic
{
	// Do not release slot elements manually: Ui.release already releases elem.children.
	self.slots.free();
}
