<*
 Virtualized data table with sticky sortable headers, resizable column dividers,
 alternating rows, keyboard navigation, and O(visible) painting.
*>
module cui::widgets;
import cui;
import std::collections::list;
import std::math;

<*
 Sort direction indicator for a `Table` column header.
*>
enum SortDir : char
{
	NONE,
	ASC,
	DESC,
}

<*
 Horizontal text alignment inside a `Table` column cell.
*>
enum CellAlign : char
{
	LEFT,
	CENTER,
	RIGHT,
}

<*
 Column configuration for `Table`.
*>
struct TableColumn
{
	String title; // borrowed header label
	float width; // initial px width; <= 0 shares remaining table width
	float min_width; // minimum resize width; <= 0 uses 48.0 px
	CellAlign align;
	bool sortable;
	bool fixed_width; // disables drag-resizing the right divider
}

<*
 Returns cell display text for `(row, col)`. May return temp memory allocated
 in `tmem`, as `Table.paint` consumes it immediately inside `@pool()`.
*>
alias TableCellTextFn = fn String(usz row, usz col, any ctx);

<*
 Custom cell renderer invoked instead of `cell_text` when provided.
*>
alias TableCellPaintFn = fn void(Painter* painter, usz row, usz col, Vec2 pos, Vec2 size, bool selected, any ctx);

<*
 Callback invoked when the user clicks a sortable column header.
*>
alias OnTableSort = fn void(Ui* ui, usz col, SortDir dir);

<*
 Visual style for `Table`. A zero `row_height` selects the active `Theme` or
 `DEFAULT_TABLE_STYLE` wholesale.
*>
struct TableStyle
{
	Color background;
	Color header_bg;
	Color header_hover;
	Color header_text;
	Color border;
	Color grid_line;
	Color row_even;
	Color row_odd;
	Color row_hover;
	Color row_selected;
	Color text;
	Color selected_text;
	Color sort_mark;
	Color thumb;
	Color thumb_hover;
	FontId font;
	float text_size;
	float header_height;
	float row_height; // 0 = resolve from Theme or DEFAULT_TABLE_STYLE
	float pad_x;
	float scrollbar_width;
	float border_width;
	Vec4 border_radius;
}

const TableStyle DEFAULT_TABLE_STYLE = {
	.background = { 0.13, 0.14, 0.18, 1.0 },
	.header_bg = { 0.18, 0.20, 0.26, 1.0 },
	.header_hover = { 0.24, 0.27, 0.35, 1.0 },
	.header_text = { 0.92, 0.93, 0.95, 1.0 },
	.border = { 0.28, 0.30, 0.38, 1.0 },
	.grid_line = { 1.0, 1.0, 1.0, 0.06 },
	.row_even = { 0.0, 0.0, 0.0, 0.0 },
	.row_odd = { 1.0, 1.0, 1.0, 0.025 },
	.row_hover = { 0.22, 0.24, 0.31, 1.0 },
	.row_selected = { 0.95, 0.60, 0.20, 0.28 },
	.text = { 0.92, 0.93, 0.95, 1.0 },
	.selected_text = { 0.98, 0.98, 1.0, 1.0 },
	.sort_mark = { 0.95, 0.60, 0.20, 1.0 },
	.thumb = { 1.0, 1.0, 1.0, 0.32 },
	.thumb_hover = { 1.0, 1.0, 1.0, 0.55 },
	.text_size = 13.0,
	.header_height = 28.0,
	.row_height = 24.0,
	.pad_x = 8.0,
	.scrollbar_width = 8.0,
	.border_width = 1.0,
	.border_radius = { 4.0, 4.0, 4.0, 4.0 },
};

<*
 Returns this style when `row_height > 0`, otherwise `DEFAULT_TABLE_STYLE`.
*>
fn TableStyle TableStyle.resolved(self)
{
	return self.row_height > 0.0f ? self : DEFAULT_TABLE_STYLE;
}

<*
 Returns this style when `row_height > 0`, otherwise the watched `Theme` style
 or `DEFAULT_TABLE_STYLE`.

 @param elem : `The element querying the style.`
*>
fn TableStyle TableStyle.resolved_for(self, Element* elem)
{
	if (self.row_height > 0.0f) return self;
	if (try theme = theme_of(elem)) return theme.table_style();
	return DEFAULT_TABLE_STYLE;
}

const float TABLE_RESIZE_HIT @local = 4.0f;

<*
 Data grid with sticky sortable header, resizable columns, and virtualized row rendering.
*>
struct Table (Widget)
{
	TableColumn[] columns; // borrowed; must outlive the element
	usz row_count;
	TableCellTextFn cell_text;
	TableCellPaintFn paint_cell;
	any ctx;
	bool has_selection;
	usz selected;
	bool has_sort;
	usz sort_col;
	SortDir sort_dir;
	OnTableSort on_sort;
	OnIndex on_select;
	OnIndex on_double_click;
	float scroll_offset;
	float scroll_offset_x;
	float step; // px per wheel unit; 0 = row_height * 2
	Vec2 size; // per axis: 0 = fill available space
	TableStyle style;

	List{float} col_widths;
	int hovered_row; // index + 1; 0 = none
	int hovered_header; // index + 1; 0 = none
	int resize_col; // column being hovered or resized + 1; 0 = none
	bool resizing;
	float resize_start_x;
	float resize_start_w;
	bool thumb_hovered;
	bool thumb_dragging;
	float drag_start_y;
	float drag_start_scroll;
}

fn float Table.col_min_width(&self, usz col)
{
	if (col >= self.columns.len) return 48.0f;
	return self.columns[col].min_width > 0.0f ? self.columns[col].min_width : 48.0f;
}

<*
 Current resolved width of column `col` in pixels.
*>
fn float Table.column_width(&self, usz col)
{
	if ((sz)col < self.col_widths.len()) return self.col_widths[(sz)col];
	if (col < self.columns.len && self.columns[col].width > 0.0f) return self.columns[col].width;
	return self.col_min_width(col);
}

fn float Table.total_columns_width(&self)
{
	float sum = 0.0f;
	foreach (w : self.col_widths) sum += w;
	return sum;
}

fn void Table.resolve_columns(&self, float avail_w)
{
	if (!self.col_widths.allocator) self.col_widths.init(mem, 0);
	if (self.col_widths.len() == (sz)self.columns.len) return;

	self.col_widths.clear();
	float fixed_sum = 0.0f;
	usz flex_count = 0;
	foreach (col : self.columns)
	{
		if (col.width > 0.0f)
		{
			fixed_sum += col.width;
		}
		else
		{
			flex_count++;
		}
	}
	float flex_w = flex_count > 0 ? math::max((avail_w - fixed_sum) / (float)flex_count, 48.0f) : 0.0f;
	for (usz i = 0; i < self.columns.len; i++)
	{
		float min_w = self.col_min_width(i);
		float w = self.columns[i].width > 0.0f ? self.columns[i].width : math::max(flex_w, min_w);
		self.col_widths.push(w);
	}
}

fn float Table.body_height(&self, Element* elem, TableStyle s)
{
	return math::max(elem.size.y - s.header_height, 0.0f);
}

fn float Table.content_height(&self, TableStyle s) => (float)self.row_count * s.row_height;

fn float Table.max_scroll_y(&self, Element* elem, TableStyle s)
{
	return math::max(self.content_height(s) - self.body_height(elem, s), 0.0f);
}

fn float Table.max_scroll_x(&self, Element* elem, TableStyle s)
{
	float bar = self.content_height(s) > self.body_height(elem, s) ? s.scrollbar_width : 0.0f;
	float view_w = math::max(elem.size.x - bar, 0.0f);
	return math::max(self.total_columns_width() - view_w, 0.0f);
}

fn bool Table.thumb_rect(&self, Element* elem, TableStyle s, Vec2* out_pos, Vec2* out_size)
{
	float body_h = self.body_height(elem, s);
	float content_h = self.content_height(s);
	if (content_h <= body_h || body_h <= 0.0f) return false;
	float track = math::max(body_h - 4.0f, 0.0f);
	float th = math::clamp(track * (body_h / content_h), 24.0f, track);
	float travel = math::max(track - th, 0.0f);
	float max_s = content_h - body_h;
	float ty = s.header_height + 2.0f + (max_s > 0.0f ? travel * (self.scroll_offset / max_s) : 0.0f);
	*out_pos = { elem.size.x - s.scrollbar_width + 1.0f, ty };
	*out_size = { math::max(s.scrollbar_width - 2.0f, 2.0f), th };
	return true;
}

fn bool Table.in_scrollbar(&self, Element* elem, TableStyle s, Vec2 pos)
{
	return self.content_height(s) > self.body_height(elem, s)
		&& pos.y >= s.header_height
		&& pos.x >= elem.size.x - s.scrollbar_width;
}

fn int Table.divider_at(&self, TableStyle s, Vec2 pos)
{
	if (pos.y < 0.0f || pos.y >= s.header_height) return -1;
	float x = -self.scroll_offset_x;
	for (usz i = 0; i < self.columns.len; i++)
	{
		x += self.column_width(i);
		if (!self.columns[i].fixed_width && math::abs(pos.x - x) <= TABLE_RESIZE_HIT)
		{
			return (int)i;
		}
	}
	return -1;
}

fn int Table.header_at(&self, Element* elem, TableStyle s, Vec2 pos)
{
	if (pos.y < 0.0f || pos.y >= s.header_height || pos.x < 0.0f || pos.x >= elem.size.x) return -1;
	float x = -self.scroll_offset_x;
	for (usz i = 0; i < self.columns.len; i++)
	{
		float w = self.column_width(i);
		if (pos.x >= x && pos.x < x + w) return (int)i;
		x += w;
	}
	return -1;
}

fn int Table.row_at(&self, Element* elem, TableStyle s, Vec2 pos)
{
	if (pos.y < s.header_height || pos.y >= elem.size.y || pos.x < 0.0f) return -1;
	float bar = self.content_height(s) > self.body_height(elem, s) ? s.scrollbar_width : 0.0f;
	if (pos.x >= elem.size.x - bar) return -1;
	int row = (int)((pos.y - s.header_height + self.scroll_offset) / s.row_height);
	return (row >= 0 && (usz)row < self.row_count) ? row : -1;
}

<*
 Clamps and applies horizontal and vertical table scroll offsets.

 @param elem : `The Table element.`
 @param x : `Horizontal scroll offset in pixels.`
 @param y : `Vertical scroll offset in pixels.`
*>
fn void Table.set_scroll(&self, Element* elem, float x, float y)
{
	TableStyle s = self.style.resolved_for(elem);
	float nx = math::clamp(x, 0.0f, self.max_scroll_x(elem, s));
	float ny = math::clamp(y, 0.0f, self.max_scroll_y(elem, s));
	if (nx == self.scroll_offset_x && ny == self.scroll_offset) return;
	self.scroll_offset_x = nx;
	self.scroll_offset = ny;
	elem.request_paint();
}

<*
 Scrolls vertically so `row` is visible below the sticky header.

 @param elem : `The Table element.`
 @param row : `Zero-based row index.`
*>
fn void Table.scroll_to(&self, Element* elem, usz row)
{
	if (row >= self.row_count) return;
	TableStyle s = self.style.resolved_for(elem);
	float body_h = self.body_height(elem, s);
	float top = (float)row * s.row_height;
	float bottom = top + s.row_height;
	if (top < self.scroll_offset)
	{
		self.set_scroll(elem, self.scroll_offset_x, top);
	}
	else if (bottom > self.scroll_offset + body_h)
	{
		self.set_scroll(elem, self.scroll_offset_x, bottom - body_h);
	}
}

<*
 Selects `row`, scrolls it into view, and optionally fires `on_select`.

 @param elem : `The Table element.`
 @param row : `Zero-based row index.`
 @param notify : `True to invoke on_select when set.`
*>
fn void Table.select(&self, Element* elem, usz row, bool notify = true)
{
	if (row >= self.row_count) return;
	self.has_selection = true;
	self.selected = row;
	self.scroll_to(elem, row);
	elem.request_paint();
	if (notify && self.on_select) self.on_select(elem.ui, row);
}

<*
 Clears the current row selection.

 @param elem : `The Table element.`
*>
fn void Table.clear_selection(&self, Element* elem)
{
	if (!self.has_selection) return;
	self.has_selection = false;
	elem.request_paint();
}

fn void Table.mount(&self, Element* elem) @dynamic
{
	elem.focusable = true;
}

<*
 Resolves column widths and clamps scroll offsets inside the offered box.

 @param elem : `The element this widget is attached to.`
 @param constraints : `The size range offered by the parent.`
 @return `The resolved table size.`
*>
fn Vec2 Table.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	TableStyle s = self.style.resolved_for(elem);
	elem.clips = true;
	elem.clip_radii = s.border_radius;

	Vec2 own = constraints.fill(self.size);
	float body_h = math::max(own.y - s.header_height, 0.0f);
	float bar = self.content_height(s) > body_h ? s.scrollbar_width : 0.0f;
	self.resolve_columns(math::max(own.x - bar, 0.0f));

	float max_y = math::max(self.content_height(s) - body_h, 0.0f);
	float max_x = math::max(self.total_columns_width() - math::max(own.x - bar, 0.0f), 0.0f);
	self.scroll_offset = math::clamp(self.scroll_offset, 0.0f, max_y);
	self.scroll_offset_x = math::clamp(self.scroll_offset_x, 0.0f, max_x);
	return own;
}

<*
 Paints background, visible body rows, sticky header (after body rows so
 scrolling never covers it), scrollbar thumb, border, and focus ring.

 @param elem : `The element this widget is attached to.`
 @param painter : `The painter collecting this element's drawings.`
*>
fn void Table.paint(&self, Element* elem, Painter* painter) @dynamic
{
	TableStyle s = self.style.resolved_for(elem);
	if (elem.size.x <= 0.0f || elem.size.y <= 0.0f) return;

	float body_h = self.body_height(elem, s);
	bool has_bar = self.content_height(s) > body_h;
	float view_w = has_bar ? math::max(elem.size.x - s.scrollbar_width, 0.0f) : elem.size.x;
	self.resolve_columns(view_w);

	painter.rect({ 0.0f, 0.0f }, elem.size, { .color = s.background, .border_radius = s.border_radius });

	// Visible body rows first.
	if (self.row_count > 0 && body_h > 0.0f && s.row_height > 0.0f)
	{
		int raw_first = (int)(self.scroll_offset / s.row_height);
		int raw_last = (int)math::ceil((self.scroll_offset + body_h) / s.row_height);
		usz first = (usz)math::clamp(raw_first, 0, (int)self.row_count);
		usz last = (usz)math::clamp(raw_last, (int)first, (int)self.row_count);

		for (usz r = first; r < last; r++)
		{
			float ry = s.header_height + (float)r * s.row_height - self.scroll_offset;
			if (ry + s.row_height <= s.header_height || ry >= elem.size.y) continue;
			bool selected = self.has_selection && r == self.selected;
			bool hovered = self.hovered_row == (int)r + 1;

			Color row_bg = ((r & 1) == 1) ? s.row_odd : s.row_even;
			if (selected)
			{
				row_bg = s.row_selected;
			}
			else if (hovered)
			{
				row_bg = s.row_hover;
			}
			if (((Vec4)row_bg).w > 0.0f)
			{
				float draw_y = math::max(ry, s.header_height);
				float draw_h = math::min(ry + s.row_height, elem.size.y) - draw_y;
				if (draw_h > 0.0f)
				{
					painter.rect({ 0.0f, draw_y }, { view_w, draw_h }, { .color = row_bg });
				}
			}

			float cx = -self.scroll_offset_x;
			Color ink = selected ? s.selected_text : s.text;
			for (usz c = 0; c < self.columns.len; c++)
			{
				float cw = self.column_width(c);
				if (cx + cw > 0.0f && cx < view_w)
				{
					if (self.paint_cell != null)
					{
						self.paint_cell(painter, r, c, { cx, ry }, { cw, s.row_height }, selected, self.ctx);
					}
					else if (self.cell_text != null)
					{
						@pool()
						{
							String txt = self.cell_text(r, c, self.ctx);
							if (txt.len > 0)
							{
								float max_w = math::max(cw - s.pad_x * 2.0f, 0.0f);
								Vec2 m = elem.ui.text.measure_box(s.font, txt, s.text_size, max_w, TextOverflow.ELLIPSIS);
								float tx = cx + s.pad_x;
								switch (self.columns[c].align)
								{
									case LEFT: break;
									case CENTER: tx = cx + (cw - m.x) * 0.5f;
									case RIGHT: tx = cx + cw - s.pad_x - m.x;
								}
								painter.text_box(
									{ tx, ry + (s.row_height - m.y) * 0.5f },
									txt,
									{ .font = s.font, .size = s.text_size, .color = ink },
									max_w,
									TextOverflow.ELLIPSIS
								);
							}
						};
					}
				}
				cx += cw;
				if (((Vec4)s.grid_line).w > 0.0f && cx > 0.0f && cx < view_w)
				{
					painter.rect({ cx, s.header_height }, { 1.0f, body_h }, { .color = s.grid_line });
				}
			}
		}
	}

	// Sticky header painted after body rows so scrolled content never draws over it.
	painter.rect({ 0.0f, 0.0f }, { elem.size.x, s.header_height }, { .color = s.header_bg });
	float hx = -self.scroll_offset_x;
	for (usz c = 0; c < self.columns.len; c++)
	{
		float cw = self.column_width(c);
		bool h_hov = self.hovered_header == (int)c + 1 && self.columns[c].sortable;
		if (h_hov && hx + cw > 0.0f && hx < elem.size.x)
		{
			painter.rect({ hx, 0.0f }, { cw, s.header_height }, { .color = s.header_hover });
		}
		if (hx + cw > 0.0f && hx < elem.size.x)
		{
			bool sorted = self.has_sort && self.sort_col == c && self.sort_dir != SortDir.NONE;
			float mark_room = sorted ? 14.0f : 0.0f;
			float max_w = math::max(cw - s.pad_x * 2.0f - mark_room, 0.0f);
			Vec2 m = elem.ui.text.measure_box(s.font, self.columns[c].title, s.text_size, max_w, TextOverflow.ELLIPSIS);
			painter.text_box(
				{ hx + s.pad_x, (s.header_height - m.y) * 0.5f },
				self.columns[c].title,
				{ .font = s.font, .size = s.text_size, .color = s.header_text },
				max_w,
				TextOverflow.ELLIPSIS
			);
			if (sorted)
			{
				float mx = hx + cw - s.pad_x - 4.0f;
				float my = s.header_height * 0.5f;
				if (self.sort_dir == SortDir.ASC)
				{
					painter.line({ mx - 4.0f, my + 2.0f }, { mx, my - 2.0f }, 1.5f, s.sort_mark);
					painter.line({ mx, my - 2.0f }, { mx + 4.0f, my + 2.0f }, 1.5f, s.sort_mark);
				}
				else
				{
					painter.line({ mx - 4.0f, my - 2.0f }, { mx, my + 2.0f }, 1.5f, s.sort_mark);
					painter.line({ mx, my + 2.0f }, { mx + 4.0f, my - 2.0f }, 1.5f, s.sort_mark);
				}
			}
		}
		hx += cw;
		if (hx > 0.0f && hx < elem.size.x)
		{
			painter.rect({ hx, 0.0f }, { 1.0f, s.header_height }, { .color = s.border });
		}
	}
	painter.rect({ 0.0f, s.header_height - 1.0f }, { elem.size.x, 1.0f }, { .color = s.border });

	// Vertical scrollbar thumb below sticky header.
	Vec2 tp;
	Vec2 ts;
	if (self.thumb_rect(elem, s, &tp, &ts))
	{
		float r = ts.x * 0.5f;
		Color tc = (self.thumb_hovered || self.thumb_dragging) ? s.thumb_hover : s.thumb;
		painter.rect(tp, ts, { .color = tc, .border_radius = { r, r, r, r } });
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

fn void Table.on_hover(&self, Element* elem, bool entered) @dynamic
{
	if (!entered && !self.resizing && !self.thumb_dragging)
	{
		if (self.hovered_row != 0 || self.hovered_header != 0 || self.resize_col != 0 || self.thumb_hovered)
		{
			self.hovered_row = 0;
			self.hovered_header = 0;
			self.resize_col = 0;
			self.thumb_hovered = false;
			elem.set_cursor(Cursor.DEFAULT);
			elem.request_paint();
		}
	}
}

fn bool Table.on_mouse(&self, Element* elem, MouseEvent event) @dynamic
{
	TableStyle s = self.style.resolved_for(elem);
	switch (event.kind)
	{
		case SCROLL:
			float step = self.step > 0.0f ? self.step : s.row_height * 2.0f;
			float dx = event.scroll_x;
			float dy = event.scroll;
			if (dx == 0.0f && event.mods.shift)
			{
				dx = dy;
				dy = 0.0f;
			}
			float nx = math::clamp(self.scroll_offset_x - dx * step, 0.0f, self.max_scroll_x(elem, s));
			float ny = math::clamp(self.scroll_offset - dy * step, 0.0f, self.max_scroll_y(elem, s));
			if (nx == self.scroll_offset_x && ny == self.scroll_offset) return false;
			self.set_scroll(elem, nx, ny);
			return true;
		case MOVE:
			if (self.resizing && self.resize_col > 0)
			{
				usz col = (usz)(self.resize_col - 1);
				float next_w = math::max(self.resize_start_w + (event.pos.x - self.resize_start_x), self.col_min_width(col));
				self.col_widths[(sz)col] = next_w;
				self.scroll_offset_x = math::clamp(self.scroll_offset_x, 0.0f, self.max_scroll_x(elem, s));
				elem.set_cursor(Cursor.RESIZE_H);
				elem.request_paint();
				return true;
			}
			if (self.thumb_dragging)
			{
				Vec2 tp;
				Vec2 ts;
				if (!self.thumb_rect(elem, s, &tp, &ts)) return true;
				float travel = math::max(self.body_height(elem, s) - 4.0f - ts.y, 0.0f);
				if (travel <= 0.0f) return true;
				float delta = event.absolute.y - self.drag_start_y;
				self.set_scroll(elem, self.scroll_offset_x, self.drag_start_scroll + (delta / travel) * self.max_scroll_y(elem, s));
				return true;
			}
			int div = self.divider_at(s, event.pos);
			int hdr = div >= 0 ? -1 : self.header_at(elem, s, event.pos);
			bool on_bar = (div < 0 && hdr < 0) && self.in_scrollbar(elem, s, event.pos);
			int row = (div < 0 && hdr < 0 && !on_bar) ? self.row_at(elem, s, event.pos) : -1;
			int want_div = div < 0 ? 0 : div + 1;
			int want_hdr = hdr < 0 ? 0 : hdr + 1;
			int want_row = row < 0 ? 0 : row + 1;
			if (want_div != self.resize_col || want_hdr != self.hovered_header || want_row != self.hovered_row || on_bar != self.thumb_hovered)
			{
				self.resize_col = want_div;
				self.hovered_header = want_hdr;
				self.hovered_row = want_row;
				self.thumb_hovered = on_bar;
				if (div >= 0)
				{
					elem.set_cursor(Cursor.RESIZE_H);
				}
				else if ((hdr >= 0 && self.columns[(usz)hdr].sortable) || on_bar)
				{
					elem.set_cursor(Cursor.POINTING_HAND);
				}
				else
				{
					elem.set_cursor(Cursor.DEFAULT);
				}
				elem.request_paint();
			}
			return false;
		case PRESS:
			if (event.button != MouseButton.LEFT) return false;
			int div = self.divider_at(s, event.pos);
			if (div >= 0)
			{
				self.resizing = true;
				self.resize_col = div + 1;
				self.resize_start_x = event.pos.x;
				self.resize_start_w = self.column_width((usz)div);
				elem.set_cursor(Cursor.RESIZE_H);
				return true;
			}
			int hdr = self.header_at(elem, s, event.pos);
			if (hdr >= 0)
			{
				usz col = (usz)hdr;
				if (self.columns[col].sortable)
				{
					SortDir next = (self.has_sort && self.sort_col == col && self.sort_dir == SortDir.ASC)
						? SortDir.DESC
						: SortDir.ASC;
					self.has_sort = true;
					self.sort_col = col;
					self.sort_dir = next;
					elem.request_paint();
					if (self.on_sort) self.on_sort(elem.ui, col, next);
				}
				return true;
			}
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
			if (event.clicks >= 2 && self.on_double_click) self.on_double_click(elem.ui, (usz)row);
			return true;
		case RELEASE:
			if (event.button != MouseButton.LEFT) return false;
			if (self.resizing)
			{
				self.resizing = false;
				int div = self.divider_at(s, event.pos);
				self.resize_col = div < 0 ? 0 : div + 1;
				elem.set_cursor(div >= 0 ? Cursor.RESIZE_H : Cursor.DEFAULT);
				return true;
			}
			if (self.thumb_dragging)
			{
				self.thumb_dragging = false;
				self.thumb_hovered = self.in_scrollbar(elem, s, event.pos);
				elem.request_paint();
				return true;
			}
			return false;
	}
}

fn bool Table.on_key(&self, Element* elem, KeyEvent event) @dynamic
{
	if (!event.down || self.row_count == 0) return false;
	TableStyle s = self.style.resolved_for(elem);
	usz page = math::max((usz)(self.body_height(elem, s) / s.row_height), (usz)1);
	usz cur = self.has_selection && self.selected < self.row_count ? self.selected : 0;

	switch (event.key)
	{
		case UP_ARROW:
			self.select(elem, !self.has_selection ? 0 : (cur > 0 ? cur - 1 : 0), true);
			return true;
		case DOWN_ARROW:
			self.select(elem, !self.has_selection ? 0 : (cur + 1 < self.row_count ? cur + 1 : self.row_count - 1), true);
			return true;
		case PAGE_UP:
			self.select(elem, cur > page ? cur - page : 0, true);
			return true;
		case PAGE_DOWN:
			self.select(elem, cur + page < self.row_count ? cur + page : self.row_count - 1, true);
			return true;
		case HOME:
			self.select(elem, 0, true);
			return true;
		case END:
			self.select(elem, self.row_count - 1, true);
			return true;
		case RETURN:
		case KP_RETURN:
			if (self.has_selection && self.selected < self.row_count && self.on_double_click)
			{
				self.on_double_click(elem.ui, self.selected);
				return true;
			}
			return false;
		default:
			return false;
	}
}

fn void Table.unmount(&self, Element* elem) @dynamic
{
	self.col_widths.free();
}
