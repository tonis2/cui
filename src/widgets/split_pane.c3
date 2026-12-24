<*
 Standalone resizable two-pane split container.

 A lightweight alternative to `AreaHost` for a single sidebar or inspector
 divider. Supports either proportional (`ratio`) or pixel-pinned (`fixed_first`)
 sizing for the first pane.
*>
module cui::widgets;
import cui;
import std::math;

<*
 Visual style for `SplitPane`. A zero `splitter_px` selects the active `Theme`
 or `DEFAULT_SPLIT_PANE_STYLE` wholesale.
*>
struct SplitPaneStyle
{
	Color splitter;
	Color splitter_hover;
	Color splitter_drag;
	float splitter_px; // 0 = resolve from Theme or DEFAULT_SPLIT_PANE_STYLE
	float min_pane; // default minimum extent per pane
}

const SplitPaneStyle DEFAULT_SPLIT_PANE_STYLE = {
	.splitter = { 0.28, 0.30, 0.38, 1.0 },
	.splitter_hover = { 0.38, 0.42, 0.52, 1.0 },
	.splitter_drag = { 0.95, 0.60, 0.20, 1.0 },
	.splitter_px = 5.0,
	.min_pane = 80.0,
};

<*
 Returns this style when `splitter_px > 0`, otherwise `DEFAULT_SPLIT_PANE_STYLE`.
*>
fn SplitPaneStyle SplitPaneStyle.resolved(self)
{
	return self.splitter_px > 0.0f ? self : DEFAULT_SPLIT_PANE_STYLE;
}

<*
 Returns this style when `splitter_px > 0`, otherwise the watched `Theme` style
 or `DEFAULT_SPLIT_PANE_STYLE`.

 @param elem : `The element querying the style.`
*>
fn SplitPaneStyle SplitPaneStyle.resolved_for(self, Element* elem)
{
	if (self.splitter_px > 0.0f) return self;
	if (try theme = theme_of(elem)) return theme.split_pane_style();
	return DEFAULT_SPLIT_PANE_STYLE;
}

<*
 Two-child container separated by a draggable divider bar.
*>
struct SplitPane (Widget)
{
	SplitAxis axis; // HORIZONTAL = side by side, VERTICAL = stacked
	float ratio; // first pane share in (0, 1); <= 0 defaults to 0.5
	float first_px; // pixel size of first pane when `fixed_first` is true
	bool fixed_first; // keep `first_px` constant across container resizes
	float min_first; // overrides style.min_pane when > 0
	float min_second; // overrides style.min_pane when > 0
	Vec2 size; // per axis: 0 = fill available space
	SplitPaneStyle style;
	OnSlide on_change; // optional; fired with the updated ratio during drags
	float bar_pos; // computed divider origin along `axis`
	bool hovered;
	bool dragging;
}

fn void SplitPane.bounds(&self, SplitPaneStyle s, float total, float* lo, float* hi)
{
	float mf = self.min_first > 0.0f ? self.min_first : s.min_pane;
	float ms = self.min_second > 0.0f ? self.min_second : s.min_pane;
	if (total >= mf + ms)
	{
		*lo = mf;
		*hi = total - ms;
	}
	else
	{
		*lo = 0.0f;
		*hi = total;
	}
}

fn bool SplitPane.over_bar(&self, Element* elem, Vec2 pos)
{
	SplitPaneStyle s = self.style.resolved_for(elem);
	float coord = self.axis == SplitAxis.HORIZONTAL ? pos.x : pos.y;
	return coord >= self.bar_pos && coord < self.bar_pos + s.splitter_px;
}

<*
 Splits offered space between up to two children around the divider bar.

 @param elem : `The element this widget is attached to.`
 @param constraints : `The size range offered by the parent.`
 @return `The resolved split container size.`
*>
fn Vec2 SplitPane.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	SplitPaneStyle s = self.style.resolved_for(elem);
	Vec2 own = constraints.fill(self.size);
	bool side = self.axis == SplitAxis.HORIZONTAL;

	float extent = side ? own.x : own.y;
	float total = math::max(extent - s.splitter_px, 0.0f);
	float first = self.fixed_first ? self.first_px : (self.ratio > 0.0f ? self.ratio : 0.5f) * total;

	float lo;
	float hi;
	self.bounds(s, total, &lo, &hi);
	first = math::clamp(first, lo, hi);
	self.bar_pos = first;
	self.ratio = total > 0.0f ? first / total : 0.5f;

	Vec2 a = side ? (Vec2){ first, own.y } : (Vec2){ own.x, first };
	Vec2 b = side ? (Vec2){ total - first, own.y } : (Vec2){ own.x, total - first };

	if (elem.children.len() >= 1)
	{
		elem.layout_child(0, cui::tight(a));
		elem.place_child(0, { 0.0f, 0.0f });
	}
	if (elem.children.len() >= 2)
	{
		elem.layout_child(1, cui::tight(b));
		elem.place_child(1, side ? (Vec2){ first + s.splitter_px, 0.0f } : (Vec2){ 0.0f, first + s.splitter_px });
	}
	return own;
}

<*
 Paints the divider bar in its resting, hovered, or dragging color.

 @param elem : `The element this widget is attached to.`
 @param painter : `The painter collecting this element's drawings.`
*>
fn void SplitPane.paint(&self, Element* elem, Painter* painter) @dynamic
{
	SplitPaneStyle s = self.style.resolved_for(elem);
	bool side = self.axis == SplitAxis.HORIZONTAL;
	Vec2 bar_pos = side ? (Vec2){ self.bar_pos, 0.0f } : (Vec2){ 0.0f, self.bar_pos };
	Vec2 bar_size = side ? (Vec2){ s.splitter_px, elem.size.y } : (Vec2){ elem.size.x, s.splitter_px };
	Color color = s.splitter;
	if (self.dragging)
	{
		color = s.splitter_drag;
	}
	else if (self.hovered)
	{
		color = s.splitter_hover;
	}
	painter.rect(bar_pos, bar_size, { .color = color });
}

<*
 Updates divider hover state and resize cursor.

 @param elem : `The element this widget is attached to.`
 @param entered : `True on enter, false on leave.`
*>
fn void SplitPane.on_hover(&self, Element* elem, bool entered) @dynamic
{
	if (!entered && !self.dragging)
	{
		self.hovered = false;
		elem.set_cursor(Cursor.DEFAULT);
		elem.request_paint();
		return;
	}
	if (entered)
	{
		Vec2 local = elem.to_local(elem.ui.input.mouse);
		bool hit = self.over_bar(elem, local);
		self.hovered = hit;
		elem.set_cursor(hit ? (self.axis == SplitAxis.HORIZONTAL ? Cursor.RESIZE_H : Cursor.RESIZE_V) : Cursor.DEFAULT);
		elem.request_paint();
	}
}

<*
 Handles dragging the divider bar and clamps pane sizes to their minimums.

 @param elem : `The element this widget is attached to.`
 @param event : `The mouse event.`
 @return `True when the event started, moved, or ended a divider drag.`
*>
fn bool SplitPane.on_mouse(&self, Element* elem, MouseEvent event) @dynamic
{
	SplitPaneStyle s = self.style.resolved_for(elem);
	bool side = self.axis == SplitAxis.HORIZONTAL;
	switch (event.kind)
	{
		case PRESS:
			if (event.button != MouseButton.LEFT || !self.over_bar(elem, event.pos)) return false;
			self.dragging = true;
			self.hovered = true;
			elem.set_cursor(side ? Cursor.RESIZE_H : Cursor.RESIZE_V);
			elem.request_paint();
			return true;
		case MOVE:
			if (!self.dragging)
			{
				bool hit = self.over_bar(elem, event.pos);
				if (hit != self.hovered)
				{
					self.hovered = hit;
					elem.set_cursor(hit ? (side ? Cursor.RESIZE_H : Cursor.RESIZE_V) : Cursor.DEFAULT);
					elem.request_paint();
				}
				return false;
			}
			float total = math::max((side ? elem.size.x : elem.size.y) - s.splitter_px, 0.0f);
			if (total <= 0.0f) return true;
			float lo;
			float hi;
			self.bounds(s, total, &lo, &hi);
			float raw = (side ? event.pos.x : event.pos.y) - s.splitter_px * 0.5f;
			float first = math::clamp(raw, lo, hi);
			self.ratio = first / total;
			if (self.fixed_first) self.first_px = first;
			elem.request_layout();
			if (self.on_change) self.on_change(elem.ui, self.ratio);
			return true;
		case RELEASE:
			if (event.button != MouseButton.LEFT || !self.dragging) return false;
			self.dragging = false;
			self.hovered = self.over_bar(elem, event.pos);
			elem.set_cursor(self.hovered ? (side ? Cursor.RESIZE_H : Cursor.RESIZE_V) : Cursor.DEFAULT);
			elem.request_paint();
			return true;
		default:
			return false;
	}
}
