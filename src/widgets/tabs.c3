<*
 Lightweight tab bar with optional child pages.

 With children attached, `Tabs` shows only `children[active]` below the tab bar
 and hides the rest with `Element.set_hidden` so each page preserves its state
 across tab switches. Without children, it acts as a standalone tab strip.
*>
module cui::widgets;
import cui;
import std::math;

<*
 Visual style for `Tabs`. A zero `height` selects the active `Theme` or
 `DEFAULT_TABS_STYLE` wholesale.
*>
struct TabsStyle
{
	Color strip_color;
	Color strip_border;
	Color tab_hover;
	Color tab_active;
	Color indicator;
	Color text_color;
	Color dim_color;
	FontId font;
	float text_size;
	float height; // 0 = resolve from Theme or DEFAULT_TABS_STYLE
	float pad_x;
	float indicator_height;
}

const TabsStyle DEFAULT_TABS_STYLE = {
	.strip_color = { 0.13, 0.14, 0.18, 1.0 },
	.strip_border = { 0.28, 0.30, 0.38, 1.0 },
	.tab_hover = { 0.28, 0.31, 0.40, 1.0 },
	.tab_active = { 0.22, 0.24, 0.31, 1.0 },
	.indicator = { 0.95, 0.60, 0.20, 1.0 },
	.text_color = { 0.92, 0.93, 0.95, 1.0 },
	.dim_color = { 0.55, 0.58, 0.66, 1.0 },
	.text_size = 13.0,
	.height = 30.0,
	.pad_x = 14.0,
	.indicator_height = 2.0,
};

<*
 Returns this style when `height > 0`, otherwise `DEFAULT_TABS_STYLE`.
*>
fn TabsStyle TabsStyle.resolved(self)
{
	return self.height > 0.0f ? self : DEFAULT_TABS_STYLE;
}

<*
 Returns this style when `height > 0`, otherwise the watched `Theme` style or
 `DEFAULT_TABS_STYLE`.

 @param elem : `The element querying the style.`
*>
fn TabsStyle TabsStyle.resolved_for(self, Element* elem)
{
	if (self.height > 0.0f) return self;
	if (try theme = theme_of(elem)) return theme.tabs_style();
	return DEFAULT_TABS_STYLE;
}

<*
 Tabbed container or standalone tab strip.
*>
struct Tabs (Widget)
{
	String[] labels; // borrowed; must outlive the element
	usz active; // index of the selected tab
	Vec2 size; // per axis: 0 = wrap content
	TabsStyle style;
	OnIndex on_change; // optional; fired when the user switches tabs
	OnIndexElem on_change_elem; // optional; same, handed this tabs element
	int hovered_tab; // index + 1; 0 = none
	int pressed_tab; // index + 1; 0 = none
}

fn float Tabs.natural_width(&self, Ui* ui, TabsStyle s)
{
	float total = 0.0f;
	foreach (label : self.labels)
	{
		total += ui.text.measure(s.font, label, s.text_size).x + s.pad_x * 2.0f;
	}
	return total;
}

fn float Tabs.tab_width(&self, Ui* ui, TabsStyle s, usz index, float max_w)
{
	if (index >= self.labels.len) return 0.0f;
	float own = ui.text.measure(s.font, self.labels[index], s.text_size).x + s.pad_x * 2.0f;
	float natural = self.natural_width(ui, s);
	if (natural <= max_w || natural <= 0.0f || max_w <= 0.0f) return own;
	return own * (max_w / natural);
}

fn int Tabs.zone_at(&self, Element* elem, Vec2 pos)
{
	TabsStyle s = self.style.resolved_for(elem);
	if (pos.y < 0.0f || pos.y >= s.height || pos.x < 0.0f) return 0;
	float x = 0.0f;
	for (usz i = 0; i < self.labels.len; i++)
	{
		float w = self.tab_width(elem.ui, s, i, elem.size.x);
		if (pos.x >= x && pos.x < x + w) return (int)i + 1;
		x += w;
	}
	return 0;
}

<*
 Lays out the active child page (hiding inactive ones) or just the tab strip.

 @param elem : `The element this widget is attached to.`
 @param constraints : `The size range offered by the parent.`
 @return `The resolved widget size.`
*>
fn Vec2 Tabs.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	TabsStyle s = self.style.resolved_for(elem);
	if (self.labels.len > 0 && self.active >= self.labels.len) self.active = 0;

	Vec2 avail = {
		self.size.x > 0.0f ? math::min(self.size.x, constraints.max.x) : constraints.max.x,
		self.size.y > 0.0f ? math::min(self.size.y, constraints.max.y) : constraints.max.y,
	};
	float strip_w = self.natural_width(elem.ui, s);

	if (elem.children.len() == 0)
	{
		return constraints.constrain(
			{
				self.size.x > 0.0f ? self.size.x : strip_w,
				self.size.y > 0.0f ? self.size.y : s.height,
			}
		);
	}

	Vec2 child_size = { 0.0f, 0.0f };
	float content_max_h = math::max(avail.y - s.height, 0.0f);
	for (sz i = 0; i < elem.children.len(); i++)
	{
		bool shown = (usz)i == self.active;
		elem.children[i].set_hidden(!shown);
		if (shown)
		{
			child_size = elem.layout_child(i, cui::loose({ avail.x, content_max_h }));
			elem.place_child(i, { 0.0f, s.height });
		}
	}

	return constraints.constrain(
		{
			self.size.x > 0.0f ? self.size.x : math::max(strip_w, child_size.x),
			self.size.y > 0.0f ? self.size.y : s.height + child_size.y,
		}
	);
}

<*
 Paints the tab strip, hover/active highlights, indicator bar, and labels.

 @param elem : `The element this widget is attached to.`
 @param painter : `The painter collecting this element's drawings.`
*>
fn void Tabs.paint(&self, Element* elem, Painter* painter) @dynamic
{
	TabsStyle s = self.style.resolved_for(elem);
	float bar_h = math::min(s.height, elem.size.y);
	if (elem.size.x <= 0.0f || bar_h <= 0.0f) return;

	painter.rect({ 0.0f, 0.0f }, { elem.size.x, bar_h }, { .color = s.strip_color });
	painter.rect({ 0.0f, math::max(bar_h - 1.0f, 0.0f) }, { elem.size.x, 1.0f }, { .color = s.strip_border });

	float x = 0.0f;
	for (usz i = 0; i < self.labels.len; i++)
	{
		float w = self.tab_width(elem.ui, s, i, elem.size.x);
		bool is_active = i == self.active;
		bool is_hover = self.hovered_tab == (int)i + 1;

		if (is_active)
		{
			painter.rect({ x, 0.0f }, { w, bar_h }, { .color = s.tab_active });
			float ind_h = math::min(s.indicator_height, bar_h);
			if (ind_h > 0.0f)
			{
				painter.rect({ x, bar_h - ind_h }, { w, ind_h }, { .color = s.indicator });
			}
			if (elem.is_focused() && elem.ui.focus_visible)
			{
				painter.rect({ x, 0.0f }, { w, bar_h }, { .border_color = focus_ring_color(elem), .border_width = 2.0f });
			}
		}
		else if (is_hover)
		{
			painter.rect({ x, 0.0f }, { w, bar_h }, { .color = s.tab_hover });
		}

		float max_text_w = math::max(w - s.pad_x * 2.0f, 0.0f);
		Vec2 measured = elem.ui.text.measure_box(s.font, self.labels[i], s.text_size, max_text_w, TextOverflow.ELLIPSIS);
		Color ink = is_active || is_hover ? s.text_color : s.dim_color;
		painter.text_box(
			{ x + (w - measured.x) * 0.5f, (bar_h - measured.y) * 0.5f },
			self.labels[i],
			{ .font = s.font, .size = s.text_size, .color = ink },
			max_text_w,
			TextOverflow.ELLIPSIS
		);
		x += w;
	}
}

fn void Tabs.mount(&self, Element* elem) @dynamic
{
	elem.focusable = true;
}

fn bool Tabs.on_key(&self, Element* elem, KeyEvent event) @dynamic
{
	if (!event.down || self.labels.len == 0) return false;
	if (event.key == Key.LEFT_ARROW)
	{
		usz next = self.active > 0 ? self.active - 1 : 0;
		if (next != self.active)
		{
			self.active = next;
			elem.request_layout();
			if (self.on_change) self.on_change(elem.ui, next);
			if (self.on_change_elem) self.on_change_elem(elem, next);
		}
		return true;
	}
	if (event.key == Key.RIGHT_ARROW)
	{
		usz last = self.labels.len - 1;
		usz next = self.active < last ? self.active + 1 : last;
		if (next != self.active)
		{
			self.active = next;
			elem.request_layout();
			if (self.on_change) self.on_change(elem.ui, next);
			if (self.on_change_elem) self.on_change_elem(elem, next);
		}
		return true;
	}
	return false;
}

<*
 Clears tab hover state when the pointer leaves the widget.

 @param elem : `The element this widget is attached to.`
 @param entered : `True on enter, false on leave.`
*>
fn void Tabs.on_hover(&self, Element* elem, bool entered) @dynamic
{
	if (!entered && self.hovered_tab != 0)
	{
		self.hovered_tab = 0;
		elem.set_cursor(Cursor.DEFAULT);
		elem.request_paint();
	}
}

<*
 Tracks hovered tab and switches `active` on click release over the same tab.

 @param elem : `The element this widget is attached to.`
 @param event : `The mouse event.`
 @return `True when the event targeted a tab.`
*>
fn bool Tabs.on_mouse(&self, Element* elem, MouseEvent event) @dynamic
{
	switch (event.kind)
	{
		case MOVE:
			int zone = self.zone_at(elem, event.pos);
			if (zone != self.hovered_tab)
			{
				self.hovered_tab = zone;
				elem.set_cursor(zone > 0 ? Cursor.POINTING_HAND : Cursor.DEFAULT);
				elem.request_paint();
			}
			return false;
		case PRESS:
			if (event.button != MouseButton.LEFT) return false;
			int zone = self.zone_at(elem, event.pos);
			if (zone == 0) return false;
			self.pressed_tab = zone;
			return true;
		case RELEASE:
			if (event.button != MouseButton.LEFT || self.pressed_tab == 0) return false;
			int started = self.pressed_tab;
			self.pressed_tab = 0;
			int zone = self.zone_at(elem, event.pos);
			if (zone == started && zone > 0)
			{
				usz next = (usz)(zone - 1);
				if (next != self.active)
				{
					self.active = next;
					elem.request_layout();
					if (self.on_change) self.on_change(elem.ui, next);
					if (self.on_change_elem) self.on_change_elem(elem, next);
				}
			}
			return true;
		default:
			return false;
	}
}
