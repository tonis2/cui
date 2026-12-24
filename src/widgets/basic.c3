<*
 Built-in widgets: leaves and layout containers implementing the Widget
 interface from module `cui`. Apps compose these or write their own widgets
 against the same interface — nothing here is special-cased by the core.

 Every widget is a plain struct: build one with a literal in a node macro, pass
 it by value (the element copies and owns it) or by pointer (borrowed, and
 mutable from a callback).
*>
module cui::widgets;
import std::collections::list;
import std::math;

import cui;
import cui::icons;

// ---------------------------------------------------------------------------

<*
 Leaf with a preferred size and an SDF rect style: fill, border and per-corner
 radii. The workhorse for cards, chips, bars and dividers.

 It has no sizing method at all — the worked example of the size-field
 convention: the `size` field is picked up by the node macros, a set component
 is pixels and a zero component fills the parent, per axis.
*>
struct Rectangle (Widget)
{
	Vec2 size; // per axis: 0 = fill the available space
	RectStyle style;
}

<*
 Draws the styled rect filling the element.

 @param elem : `The element this widget is attached to.`
 @param painter : `The painter to draw into, in element-local coordinates.`
*>
fn void Rectangle.paint(&self, Element* elem, Painter* painter) @dynamic
{
	painter.rect({ 0, 0 }, elem.size, self.style);
}

// ---------------------------------------------------------------------------
// Column / Row: stack children along one axis with a gap.

<*
 How a Column or Row distributes slack along its MAIN axis (vertical for a
 Column, horizontal for a Row).
*>
enum MainAlign
{
	START,
	CENTER,
	END,
	SPACE_BETWEEN, // slack becomes equal extra spacing between children
}

<*
 How a Column or Row aligns children across its CROSS axis (horizontal for a
 Column, vertical for a Row).
*>
enum CrossAlign
{
	START,
	CENTER,
	END,
	STRETCH,
}

<*
 Where an already-measured box sits inside a bigger one — the offset to hand
 `place_child` once the child's size is known.

 The margin is a gap from the edges the box is pushed against, so it applies to
 START and END and is ignored on a CENTER axis, where there is no edge to sit
 against. A child bigger than the space it is aligned in overflows the far edge
 rather than being clamped: aligning is not sizing, and silently pulling it back
 would hide a constraint bug rather than show it.

 @param outer : `The space to align within.`
 @param inner : `The size of the box being placed.`
 @param h : `Horizontal edge: START = left, END = right.`
 @param v : `Vertical edge: START = top, END = bottom.`
 @param margin : `Gap from the anchored edges; ignored per centered axis.`
 @return `The inner box's origin, relative to the outer box.`
*>
fn Vec2 align_in(Vec2 outer, Vec2 inner, CrossAlign h, CrossAlign v, Vec2 margin = { 0, 0 })
{
	Vec2 pos;
	switch (h)
	{
		case START:
		case STRETCH:
			pos.x = margin.x;
		case CENTER: pos.x = (outer.x - inner.x) / 2;
		case END: pos.x = outer.x - inner.x - margin.x;
	}
	switch (v)
	{
		case START:
		case STRETCH:
			pos.y = margin.y;
		case CENTER: pos.y = (outer.y - inner.y) / 2;
		case END: pos.y = outer.y - inner.y - margin.y;
	}
	return pos;
}

<*
 Expands a single child to fill its share of remaining main-axis space inside a
 `Row` or `Column`. Outside a flex container it passes constraints straight
 through to its child.
*>
struct Expanded (Widget)
{
	float flex; // weight relative to sibling flex items; <= 0 means 1.0
}

<*
 Passes offered constraints to the single child and returns its size.

 @param elem : `The element this widget is attached to.`
 @param constraints : `The size range offered by the parent.`
 @return `The child size clamped to constraints, or constraints.min when empty.`
*>
fn Vec2 Expanded.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	if (elem.children.len() == 0) return constraints.min;
	Vec2 child = elem.layout_child(0, constraints);
	elem.place_child(0, { 0, 0 });
	return constraints.constrain(child);
}

<*
 Empty flexible gap inside a `Row` or `Column` that absorbs remaining main-axis
 space. Outside a flex container it takes `min_size` along zeroed space.
*>
struct Spacer (Widget)
{
	float flex; // weight relative to sibling flex items; <= 0 means 1.0
	float min_size; // minimum main-axis extent in px
}

<*
 Returns zero (or `min_size` clamped) when laid out outside `Row`/`Column`.

 @param elem : `The element this widget is attached to.`
 @param constraints : `The size range offered by the parent.`
 @return `The resolved empty space.`
*>
fn Vec2 Spacer.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	float min_s = math::max(self.min_size, 0.0f);
	return constraints.constrain({ min_s, min_s });
}

fn float flex_weight(Element* child) @local
{
	if (child.is_widget(Expanded))
	{
		float f = child.widget_as(Expanded).flex;
		return f > 0.0f ? f : 1.0f;
	}
	if (child.is_widget(Spacer))
	{
		float f = child.widget_as(Spacer).flex;
		return f > 0.0f ? f : 1.0f;
	}
	return 0.0f;
}

<*
 Stacks children vertically with a gap between them.

 By default it wraps its content; a non-zero `size` fixes that axis, and the
 alignments distribute whatever slack the fixed size (or the incoming
 constraints) creates. A wrap-content Column has no slack, so alignment only
 shows when something forces it bigger than its children. `Expanded` and
 `Spacer` children share remaining height proportionally in a second pass.
*>
struct Column (Widget)
{
	float gap;
	Vec2 size; // per axis: 0 = wrap content
	MainAlign main_align;
	CrossAlign cross_align;
}

<*
 Lays children out top to bottom, then aligns them in whatever slack is left.

 @param elem : `The element this widget is attached to.`
 @param constraints : `The size range offered by the parent.`
 @return `The size taken: content-sized per axis unless size fixes it.`
*>
fn Vec2 Column.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	sz count      = elem.children.len();
	float content = 0;
	float cross   = 0;

	// A fixed size is what the children are offered, not just what this widget
	// returns: a 400px-wide Column hands its children 400 as their max width,
	// whatever it was offered itself. That top-down cap is what lets a
	// fill-width child — a zero size field, a bare container — inherit the
	// column's width instead of the window's.
	// 
	// A cap rather than `constraints.fill`: fill would raise a size smaller than
	// the incoming minimum back up to it, and what the children are offered has
	// to be what this Column was told to be, not what its parent would prefer.
	Vec2 avail = {
		self.size.x > 0 ? math::min(self.size.x, constraints.max.x) : constraints.max.x,
		self.size.y > 0 ? math::min(self.size.y, constraints.max.y) : constraints.max.y,
	};

	bool stretch     = self.cross_align == CrossAlign.STRETCH;
	bool fixed_cross = (self.size.x > 0.0f || constraints.min.x == constraints.max.x) && avail.x < cui::UNBOUNDED * 0.5f;
	float cross_min  = (stretch && fixed_cross) ? avail.x : 0.0f;

	float total_flex = 0;
	for (sz i = 0; i < count; i++) total_flex += flex_weight(elem.children[i]);

	if (total_flex == 0.0f)
	{
		for (sz i = 0; i < count; i++)
		{
			float remaining = math::max(avail.y - content, 0.0f);
			Vec2 child_size = elem.layout_child(i, { .min = { cross_min, 0.0f }, .max = { avail.x, remaining } });
			content += child_size.y;
			if (i + 1 < count) content += self.gap;
			cross = math::max(cross, child_size.x);
		}
	}
	else if (avail.y >= cui::UNBOUNDED * 0.5f)
	{
		for (sz i = 0; i < count; i++)
		{
			Element* child = elem.children[i];
			Vec2 child_size;
			if (child.is_widget(Spacer))
			{
				float min_s = math::max(child.widget_as(Spacer).min_size, 0.0f);
				child_size = elem.layout_child(i, cui::tight({ 0.0f, min_s }));
			}
			else
			{
				child_size = elem.layout_child(i, { .min = { cross_min, 0.0f }, .max = { avail.x, cui::UNBOUNDED } });
			}
			content += child_size.y;
			if (i + 1 < count) content += self.gap;
			cross = math::max(cross, child_size.x);
		}
	}
	else
	{
		float total_gap = count > 1 ? self.gap * (float)(count - 1) : 0.0f;
		float fixed     = 0.0f;
		for (sz i = 0; i < count; i++)
		{
			if (flex_weight(elem.children[i]) > 0.0f) continue;
			float remaining = math::max(avail.y - fixed - total_gap, 0.0f);
			Vec2 child_size = elem.layout_child(i, { .min = { cross_min, 0.0f }, .max = { avail.x, remaining } });
			fixed += child_size.y;
			cross = math::max(cross, child_size.x);
		}

		float free_space = math::max(avail.y - fixed - total_gap, 0.0f);
		for (sz i = 0; i < count; i++)
		{
			Element* child = elem.children[i];
			float w = flex_weight(child);
			if (w == 0.0f) continue;
			float share = free_space * (w / total_flex);
			Vec2 child_size;
			if (child.is_widget(Spacer))
			{
				float min_s = math::max(child.widget_as(Spacer).min_size, 0.0f);
				child_size = elem.layout_child(i, cui::tight({ 0.0f, math::max(share, min_s) }));
			}
			else
			{
				child_size = elem.layout_child(i, { .min = { cross_min, share }, .max = { avail.x, share } });
			}
			cross = math::max(cross, child_size.x);
		}

		content = total_gap;
		for (sz i = 0; i < count; i++) content += elem.children[i].size.y;
	}

	Vec2 own = constraints.constrain(
		{
			self.size.x > 0 ? self.size.x : cross,
			self.size.y > 0 ? self.size.y : content,
		}
	);

	if (stretch && !fixed_cross && own.x > 0.0f)
	{
		bool relayout_any = false;
		for (sz i = 0; i < count; i++)
		{
			Element* child = elem.children[i];
			if (child.is_widget(Spacer) || child.size.x == own.x) continue;
			if (flex_weight(child) > 0.0f && avail.y < cui::UNBOUNDED * 0.5f)
			{
				elem.layout_child(i, cui::tight({ own.x, child.size.y }));
			}
			else
			{
				elem.layout_child(i, { .min = { own.x, 0.0f }, .max = { own.x, avail.y } });
			}
			relayout_any = true;
		}
		if (relayout_any)
		{
			content = count > 1 ? self.gap * (float)(count - 1) : 0.0f;
			for (sz i = 0; i < count; i++) content += elem.children[i].size.y;
			if (self.size.y == 0.0f) own = constraints.constrain({ own.x, content });
		}
	}

	float leftover = math::max(own.y - content, 0.0f);
	float cursor   = 0;
	float step     = self.gap;
	switch (self.main_align)
	{
		case START: break;
		case CENTER: cursor = leftover / 2;
		case END: cursor = leftover;
		case SPACE_BETWEEN: if (count > 1) step += leftover / (float)(count - 1);
	}

	for (sz i = 0; i < count; i++)
	{
		Element* child = elem.children[i];
		float x        = align_in(own, child.size, self.cross_align, CrossAlign.START).x;
		elem.place_child(i, { x, cursor });
		cursor += child.size.y + step;
	}
	return own;
}

<*
 Stacks children left to right with a gap between them — the horizontal twin of
 Column, with the same wrap-content, alignment, and flex rules.
*>
struct Row (Widget)
{
	float gap;
	Vec2 size; // per axis: 0 = wrap content
	MainAlign main_align;
	CrossAlign cross_align;
}

<*
 Lays children out left to right, then aligns them in whatever slack is left.

 @param elem : `The element this widget is attached to.`
 @param constraints : `The size range offered by the parent.`
 @return `The size taken: content-sized per axis unless size fixes it.`
*>
fn Vec2 Row.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	sz count      = elem.children.len();
	float content = 0;
	float cross   = 0;

	// Same top-down cap as Column: a fixed size is offered to the children, so
	// fill-height children inherit a fixed-height Row rather than the window.
	Vec2 avail = {
		self.size.x > 0 ? math::min(self.size.x, constraints.max.x) : constraints.max.x,
		self.size.y > 0 ? math::min(self.size.y, constraints.max.y) : constraints.max.y,
	};

	bool stretch     = self.cross_align == CrossAlign.STRETCH;
	bool fixed_cross = (self.size.y > 0.0f || constraints.min.y == constraints.max.y) && avail.y < cui::UNBOUNDED * 0.5f;
	float cross_min  = (stretch && fixed_cross) ? avail.y : 0.0f;

	float total_flex = 0;
	for (sz i = 0; i < count; i++) total_flex += flex_weight(elem.children[i]);

	if (total_flex == 0.0f)
	{
		for (sz i = 0; i < count; i++)
		{
			float remaining = math::max(avail.x - content, 0.0f);
			Vec2 child_size = elem.layout_child(i, { .min = { 0.0f, cross_min }, .max = { remaining, avail.y } });
			content += child_size.x;
			if (i + 1 < count) content += self.gap;
			cross = math::max(cross, child_size.y);
		}
	}
	else if (avail.x >= cui::UNBOUNDED * 0.5f)
	{
		for (sz i = 0; i < count; i++)
		{
			Element* child = elem.children[i];
			Vec2 child_size;
			if (child.is_widget(Spacer))
			{
				float min_s = math::max(child.widget_as(Spacer).min_size, 0.0f);
				child_size = elem.layout_child(i, cui::tight({ min_s, 0.0f }));
			}
			else
			{
				child_size = elem.layout_child(i, { .min = { 0.0f, cross_min }, .max = { cui::UNBOUNDED, avail.y } });
			}
			content += child_size.x;
			if (i + 1 < count) content += self.gap;
			cross = math::max(cross, child_size.y);
		}
	}
	else
	{
		float total_gap = count > 1 ? self.gap * (float)(count - 1) : 0.0f;
		float fixed     = 0.0f;
		for (sz i = 0; i < count; i++)
		{
			if (flex_weight(elem.children[i]) > 0.0f) continue;
			float remaining = math::max(avail.x - fixed - total_gap, 0.0f);
			Vec2 child_size = elem.layout_child(i, { .min = { 0.0f, cross_min }, .max = { remaining, avail.y } });
			fixed += child_size.x;
			cross = math::max(cross, child_size.y);
		}

		float free_space = math::max(avail.x - fixed - total_gap, 0.0f);
		for (sz i = 0; i < count; i++)
		{
			Element* child = elem.children[i];
			float w = flex_weight(child);
			if (w == 0.0f) continue;
			float share = free_space * (w / total_flex);
			Vec2 child_size;
			if (child.is_widget(Spacer))
			{
				float min_s = math::max(child.widget_as(Spacer).min_size, 0.0f);
				child_size = elem.layout_child(i, cui::tight({ math::max(share, min_s), 0.0f }));
			}
			else
			{
				child_size = elem.layout_child(i, { .min = { share, cross_min }, .max = { share, avail.y } });
			}
			cross = math::max(cross, child_size.y);
		}

		content = total_gap;
		for (sz i = 0; i < count; i++) content += elem.children[i].size.x;
	}

	Vec2 own = constraints.constrain(
		{
			self.size.x > 0 ? self.size.x : content,
			self.size.y > 0 ? self.size.y : cross,
		}
	);

	if (stretch && !fixed_cross && own.y > 0.0f)
	{
		bool relayout_any = false;
		for (sz i = 0; i < count; i++)
		{
			Element* child = elem.children[i];
			if (child.is_widget(Spacer) || child.size.y == own.y) continue;
			if (flex_weight(child) > 0.0f && avail.x < cui::UNBOUNDED * 0.5f)
			{
				elem.layout_child(i, cui::tight({ child.size.x, own.y }));
			}
			else
			{
				elem.layout_child(i, { .min = { 0.0f, own.y }, .max = { avail.x, own.y } });
			}
			relayout_any = true;
		}
		if (relayout_any)
		{
			content = count > 1 ? self.gap * (float)(count - 1) : 0.0f;
			for (sz i = 0; i < count; i++) content += elem.children[i].size.x;
			if (self.size.x == 0.0f) own = constraints.constrain({ content, own.y });
		}
	}

	float leftover = math::max(own.x - content, 0.0f);
	float cursor   = 0;
	float step     = self.gap;
	switch (self.main_align)
	{
		case START: break;
		case CENTER: cursor = leftover / 2;
		case END: cursor = leftover;
		case SPACE_BETWEEN: if (count > 1) step += leftover / (float)(count - 1);
	}

	for (sz i = 0; i < count; i++)
	{
		Element* child = elem.children[i];
		float y        = align_in(own, child.size, CrossAlign.START, self.cross_align).y;
		elem.place_child(i, { cursor, y });
		cursor += child.size.x + step;
	}
	return own;
}

// ---------------------------------------------------------------------------

<*
 Per-edge insets in pixels.
*>
struct Insets
{
	float left;
	float top;
	float right;
	float bottom;
}

<*
 Insets with the same value on every edge.

 @param value : `The inset in pixels.`
 @return `The insets.`
*>
fn Insets insets_all(float value)
{
	return { value, value, value, value };
}

<*
 Insets around a single child; sizes itself to child + insets. Takes one child
 and ignores any others.
*>
struct Padding (Widget)
{
	Insets insets;
}

<*
 Shrinks the constraints by the insets, lays the child out inside them, and
 takes the size of the child plus the insets.

 @param elem : `The element this widget is attached to.`
 @param constraints : `The size range offered by the parent.`
 @return `The size taken: child + insets, clamped.`
*>
fn Vec2 Padding.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	Vec2 pad = {
		self.insets.left + self.insets.right,
		self.insets.top + self.insets.bottom,
	};

	Vec2 child_size = { 0, 0 };
	if (elem.children.len() > 0)
	{
		child_size = elem.layout_child(0, constraints.deflate(pad));
		elem.place_child(0, { self.insets.left, self.insets.top });
	}
	return constraints.constrain(child_size + pad);
}

// ---------------------------------------------------------------------------

<*
 Absolute container: children are positioned by `Element.set_offset` and sized by
 their own layout under loose constraints. The escape hatch from the
 constraint-driven containers — and the base for overlays, badges and anything
 animated by moving a handle.
*>
struct Stack (Widget)
{
	Vec2 size; // zero on an axis = fill the available space
}

<*
 Fills the available space (unless `size` fixes an axis) and lays every child out
 loosely; placement is left to whoever holds the child handles.

 @param elem : `The element this widget is attached to.`
 @param constraints : `The size range offered by the parent.`
 @return `The size taken.`
*>
fn Vec2 Stack.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	Vec2 own = constraints.fill(self.size);
	elem.layout_children(cui::loose(own));
	return own;
}

// ---------------------------------------------------------------------------

<*
 Default drop shadow colour used when `Card.shadow_color` has zero alpha.
*>
const Color CARD_SHADOW_COLOR = { 0.0, 0.0, 0.0, 0.45 };

<*
 Content-wrapping surface with optional fill, border, corner radii, insets and
 drop shadow. Unlike `Stack`, zero axes hug the largest child plus insets
 instead of expanding to `constraints.max`; unlike `PopupPanel`, it respects the
 incoming constraints.

 Consumes presses and releases on its chrome so clicks on a floating card do not
 leak to a viewport or outside-click catcher behind it.
*>
struct Card (Widget)
{
	Vec2 size; // per axis: 0 = wrap content
	Vec2 min_size; // minimum wrapped size per axis when `size` is 0
	Vec2 max_size; // maximum wrapped size per axis when `size` is 0
	RectStyle style;
	Insets insets;
	float shadow; // drop shadow blur in px; 0 = no shadow
	Color shadow_color; // zero alpha = CARD_SHADOW_COLOR (when shadow > 0)
}

<*
 Lays children out loosely inside the insets (capped by any fixed `size` or
 `max_size` axis) and sizes to the largest child plus insets (floored by
 `min_size`) unless `size` fixes an axis.

 @param elem : `The element this widget is attached to.`
 @param constraints : `The size range offered by the parent.`
 @return `The size taken: content + insets per wrapping axis, clamped.`
*>
fn Vec2 Card.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	Vec2 pad = {
		self.insets.left + self.insets.right,
		self.insets.top + self.insets.bottom,
	};
	float avail_x = self.size.x > 0
		? math::min(self.size.x, constraints.max.x)
		: (self.max_size.x > 0 ? math::min(self.max_size.x, constraints.max.x) : constraints.max.x);
	float avail_y = self.size.y > 0
		? math::min(self.size.y, constraints.max.y)
		: (self.max_size.y > 0 ? math::min(self.max_size.y, constraints.max.y) : constraints.max.y);
	Constraints inner = cui::loose({
		math::max(avail_x - pad.x, 0.0f),
		math::max(avail_y - pad.y, 0.0f),
	});

	Vec2 content = { 0, 0 };
	for (sz i = 0; i < elem.children.len(); i++)
	{
		Vec2 child = elem.layout_child(i, inner);
		elem.place_child(i, { self.insets.left, self.insets.top });
		content.x = math::max(content.x, child.x);
		content.y = math::max(content.y, child.y);
	}

	float w = self.size.x > 0 ? self.size.x : math::max(content.x + pad.x, self.min_size.x);
	float h = self.size.y > 0 ? self.size.y : math::max(content.y + pad.y, self.min_size.y);
	return constraints.constrain({ w, h });
}

<*
 Draws the optional drop shadow, then the card rect filling the element.

 @param elem : `The element this widget is attached to.`
 @param painter : `The painter to draw into, in element-local coordinates.`
*>
fn void Card.paint(&self, Element* elem, Painter* painter) @dynamic
{
	RectStyle style = self.style;
	Color sc = self.shadow_color;
	bool style_unset = ((Vec4)style.color).w == 0.0f && style.border_width == 0.0f && style.texture == cui::NO_TEXTURE;
	if (style_unset || ((Vec4)sc).w == 0.0f)
	{
		if (try theme = theme_of(elem))
		{
			if (style_unset)
			{
				style = {
					.color = theme.panel,
					.border_color = theme.border,
					.border_width = 1.0f,
					.border_radius = theme.radii(),
				};
			}
			if (((Vec4)sc).w == 0.0f) sc = theme.shadow;
		}
	}
	if (self.shadow > 0)
	{
		if (((Vec4)sc).w == 0.0f) sc = CARD_SHADOW_COLOR;
		painter.rect_shadow({ 0, 0 }, elem.size, self.shadow, sc, style.border_radius);
	}
	painter.rect({ 0, 0 }, elem.size, style);
}

<*
 Consumes presses and releases so clicks on card padding or chrome do not fall
 through to whatever sits underneath; scrolls still bubble.

 @param elem : `The element this widget is attached to.`
 @param event : `The mouse event.`
 @return `True for press and release events.`
*>
fn bool Card.on_mouse(&self, Element* elem, MouseEvent event) @dynamic
{
	return event.kind == MouseEventKind.PRESS || event.kind == MouseEventKind.RELEASE;
}

<*
 Content-wrapping panel drawn with a 9-slice texture so corners stay crisp at
 any size. Zero `size` axes wrap the largest child plus `insets`.
*>
struct NineSlice (Widget)
{
	Vec2 size; // per axis: 0 = wrap content
	NineSliceStyle style;
	Insets insets;
}

<*
 Lays children out loosely inside `insets` (capped by fixed `size` axes).

 @param elem : `The element this widget is attached to.`
 @param constraints : `The size range offered by the parent.`
 @return `The resolved panel size.`
*>
fn Vec2 NineSlice.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	Vec2 pad = {
		self.insets.left + self.insets.right,
		self.insets.top + self.insets.bottom,
	};
	Vec2 avail = {
		self.size.x > 0 ? math::min(self.size.x, constraints.max.x) : constraints.max.x,
		self.size.y > 0 ? math::min(self.size.y, constraints.max.y) : constraints.max.y,
	};
	Constraints inner = cui::loose({
		math::max(avail.x - pad.x, 0.0f),
		math::max(avail.y - pad.y, 0.0f),
	});

	Vec2 content = { 0, 0 };
	for (sz i = 0; i < elem.children.len(); i++)
	{
		Vec2 child = elem.layout_child(i, inner);
		elem.place_child(i, { self.insets.left, self.insets.top });
		content.x = math::max(content.x, child.x);
		content.y = math::max(content.y, child.y);
	}

	return constraints.constrain(
		{
			self.size.x > 0 ? self.size.x : content.x + pad.x,
			self.size.y > 0 ? self.size.y : content.y + pad.y,
		}
	);
}

<*
 Draws the 9-slice panel filling the element.

 @param elem : `The element this widget is attached to.`
 @param painter : `The painter to draw into, in element-local coordinates.`
*>
fn void NineSlice.paint(&self, Element* elem, Painter* painter) @dynamic
{
	painter.nine_slice({ 0, 0 }, elem.size, self.style);
}

// ---------------------------------------------------------------------------

<*
 Clips the subtree of its single child — including anything that subtree
 overflows — to its own bounds, optionally rounded. Sizes itself to the child.

 The clip is resolved per fragment in the shader, so rounded corners get the same
 antialiasing as shape edges. Hit testing is gated by the rect: a point in a
 clipped-away rounded corner still hits (corners are visual only, like
 transforms).
*>
struct Clip (Widget)
{
	Vec4 radii; // per-corner px {TL, TR, BR, BL}; zero = square
}

<*
 Marks the element as clipping, then sizes itself to its child.

 @param elem : `The element this widget is attached to.`
 @param constraints : `The size range offered by the parent.`
 @return `The size of the child, clamped; zero when there is no child.`
*>
fn Vec2 Clip.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	elem.clips = true;
	elem.clip_radii = self.radii;

	Vec2 size = { 0, 0 };
	if (elem.children.len() > 0)
	{
		size = elem.layout_child(0, constraints);
		elem.place_child(0, { 0, 0 });
	}
	return constraints.constrain(size);
}

// ---------------------------------------------------------------------------

<*
 Pins a single child to a corner, edge or center of whatever space this widget
 is offered, with a margin from the anchored edges. It fills that space itself
 (transparently — the pointer passes through to what is underneath, though the
 child stays interactive), so the child's position follows every relayout: an
 overlay anchored END/START sits at the top-right of its pane however the pane
 resizes, where a hand-set offset would have to be recomputed by hand.
*>
struct Anchored (Widget)
{
	CrossAlign h; // START = left, END = right
	CrossAlign v; // START = top, END = bottom
	Vec2 margin; // gap from the anchored edges; ignored per centered axis
}

// The whole point of the widget is that it fills a space it does not itself
// occupy: it covers its pane so the child can be positioned against the pane's
// edges, and the pointer has to reach whatever is painted underneath.
fn void Anchored.mount(&self, Element* elem) @dynamic
{
	elem.ignores_pointer = true;
}

<*
 Fills the offered space and places the child against the chosen edges.

 @param elem : `The element this widget is attached to.`
 @param constraints : `The size range offered by the parent.`
 @return `The size taken: everything offered.`
*>
fn Vec2 Anchored.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	Vec2 own = constraints.max;
	if (elem.children.len() > 0)
	{
		Vec2 child = elem.layout_child(0, cui::loose(own));
		elem.place_child(0, align_in(own, child, self.h, self.v, self.margin));
	}
	return own;
}

// ---------------------------------------------------------------------------

<*
 Default scroll distance per wheel unit, in pixels — used when `Scroll.step` is
 zero.
*>
const float SCROLL_STEP_DEFAULT = 40.0;

<*
 Width of the scrollbar indicator pill, in pixels.
*>
const float THUMB_WIDTH = 6.0;

<*
 Gap between the indicator pill and the edges of the viewport, in pixels.
*>
const float THUMB_MARGIN = 2.0;

<*
 Shortest the indicator pill gets, however long the content — in pixels.
*>
const float THUMB_MIN = 24.0;

<*
 Indicator color used when `Scroll.thumb_color` is left at zero alpha.
*>
const Color THUMB_COLOR_DEFAULT = { 1.0, 1.0, 1.0, 0.35 };
const Color THUMB_HOVER_COLOR_DEFAULT = { 1.0, 1.0, 1.0, 0.55 };

<*
 A clipped viewport over one child laid out with unbounded height (and
 optionally unbounded width when `horizontal` is true).

 Takes exactly ONE node child (the content). `children[1]` is the internal
 vertical scrollbar thumb, and when `horizontal` is true `children[2]` is the
 horizontal thumb. Do not append children to a Scroll directly.

 Wheel events move the content; at either end the event is left unconsumed, so
 an enclosing Scroll can take over. Both thumbs can be dragged with the pointer.
*>
struct Scroll (Widget)
{
	Vec2 size; // per axis: 0 = fill the available space
	float scroll_offset; // px scrolled down, clamped to [0, content - viewport]
	float scroll_offset_x; // px scrolled right when `horizontal` is true
	float step; // px per wheel unit; 0 = SCROLL_STEP_DEFAULT
	Vec4 radii; // viewport corner radii (rounded clipping)
	Color thumb_color; // zero alpha = THUMB_COLOR_DEFAULT
	Color thumb_hover_color; // zero alpha = THUMB_HOVER_COLOR_DEFAULT
	bool horizontal; // enable horizontal scrolling and mount horizontal thumb
	bool no_vertical; // disable vertical scrolling when true
	float content_extent; // content height, remembered by layout for on_mouse
	float content_extent_x; // content width, remembered by layout for on_mouse
	// The viewport and offset the trees below were last painted for, so layout can
	// tell a resize or a clamp from a pass that moved nothing. See `repaint_trees`.
	Vec2 painted_viewport;
	float painted_offset;
}

<*
 Asks every Tree under `elem` to paint again.

 A Tree paints only the rows in view, and a wheel tick re-emits cached drawings
 without painting, so after the content moves under the clip the rows that just
 came into view have not been drawn. This is the whole cost of that: one walk of
 the content, and a repaint of each Tree in it, which is itself only the rows on
 screen.
*>
fn void repaint_trees(Element* elem)
{
	if (elem.is_widget(Tree)) elem.request_paint();
	foreach (child : elem.children) repaint_trees(child);
}

<*
 Draggable scrollbar indicator pill mounted internally by `Scroll`.
*>
struct ScrollThumb (Widget)
{
	Color color;
	Color hover_color;
	bool visible;
	bool horizontal;
	bool hovered;
	bool dragging;
	float drag_start_mouse;
	float drag_start_offset;
}

<*
 Draws the pill, or nothing while the content fits.

 @param elem : `The element this widget is attached to.`
 @param painter : `The painter to draw into, in element-local coordinates.`
*>
fn void ScrollThumb.paint(&self, Element* elem, Painter* painter) @dynamic
{
	if (!self.visible) return;
	float r = (self.horizontal ? elem.size.y : elem.size.x) * 0.5f;
	Color c = self.hovered || self.dragging ? self.hover_color : self.color;
	painter.rect({ 0, 0 }, elem.size, { .color = c, .border_radius = { r, r, r, r } });
}

fn void ScrollThumb.on_hover(&self, Element* elem, bool entered) @dynamic
{
	self.hovered = entered;
	if (entered && self.visible)
	{
		elem.set_cursor(Cursor.POINTING_HAND);
	}
	else if (!entered && !self.dragging)
	{
		elem.set_cursor(Cursor.DEFAULT);
	}
	elem.request_paint();
}

fn bool ScrollThumb.on_mouse(&self, Element* elem, MouseEvent event) @dynamic
{
	if (!self.visible || elem.parent == null || !elem.parent.is_widget(Scroll)) return false;
	Element* scroll_elem = elem.parent;
	Scroll* scroll = scroll_elem.widget_as(Scroll);
	switch (event.kind)
	{
		case PRESS:
			if (event.button != MouseButton.LEFT) return false;
			self.dragging = true;
			self.drag_start_mouse = self.horizontal ? event.absolute.x : event.absolute.y;
			self.drag_start_offset = self.horizontal ? scroll.scroll_offset_x : scroll.scroll_offset;
			elem.request_paint();
			return true;
		case MOVE:
			if (!self.dragging) return false;
			bool show_v = !scroll.no_vertical && scroll.content_extent > scroll_elem.size.y;
			bool show_h = scroll.horizontal && scroll.content_extent_x > scroll_elem.size.x;
			float corner = show_v && show_h ? THUMB_WIDTH + THUMB_MARGIN : 0.0f;
			float track = math::max((self.horizontal ? scroll_elem.size.x : scroll_elem.size.y) - 2 * THUMB_MARGIN - corner, 0.0f);
			float travel = math::max(track - (self.horizontal ? elem.size.x : elem.size.y), 0.0f);
			if (travel <= 0.0f) return true;
			float max_scroll = self.horizontal
				? math::max(scroll.content_extent_x - scroll_elem.size.x, 0.0f)
				: math::max(scroll.content_extent - scroll_elem.size.y, 0.0f);
			float delta = (self.horizontal ? event.absolute.x : event.absolute.y) - self.drag_start_mouse;
			float next = self.drag_start_offset + (delta / travel) * max_scroll;
			if (self.horizontal)
			{
				scroll.set_scroll(scroll_elem, next, scroll.scroll_offset);
			}
			else
			{
				scroll.set_scroll(scroll_elem, scroll.scroll_offset_x, next);
			}
			return true;
		case RELEASE:
			if (event.button != MouseButton.LEFT || !self.dragging) return false;
			self.dragging = false;
			elem.request_paint();
			return true;
		default:
			return false;
	}
}

<*
 Sizes the viewport, lays the content out on enabled scrolling axes, clamps
 scroll offsets, and updates internal thumbs.

 @param elem : `The element this widget is attached to.`
 @param constraints : `The size range offered by the parent.`
 @require elem.children.len() >= 1 : `A Scroll takes exactly one node child: the content to scroll.`
 @return `The size of the viewport.`
*>
fn Vec2 Scroll.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	Color color = ((Vec4)self.thumb_color).w > 0 ? self.thumb_color : THUMB_COLOR_DEFAULT;
	Color hover_color = ((Vec4)self.thumb_hover_color).w > 0 ? self.thumb_hover_color : THUMB_HOVER_COLOR_DEFAULT;

	if (elem.children.len() == 1)
	{
		Element* thumb = elem.ui.@node((ScrollThumb) { .color = color, .hover_color = hover_color });
		thumb.parent = elem;
		elem.children.push(thumb);
	}
	if (self.horizontal && elem.children.len() == 2)
	{
		Element* hthumb = elem.ui.@node((ScrollThumb) { .color = color, .hover_color = hover_color, .horizontal = true });
		hthumb.parent = elem;
		elem.children.push(hthumb);
	}

	Vec2 viewport = constraints.fill(self.size);
	Vec2 content = elem.layout_child(
		0,
		cui::loose(
			{
				self.horizontal ? cui::UNBOUNDED : viewport.x,
				self.no_vertical ? viewport.y : cui::UNBOUNDED,
			}
		)
	);
	self.content_extent_x = content.x;
	self.content_extent = content.y;

	float max_x = self.horizontal ? math::max(content.x - viewport.x, 0.0f) : 0.0f;
	float max_y = self.no_vertical ? 0.0f : math::max(content.y - viewport.y, 0.0f);
	self.scroll_offset_x = math::clamp(self.scroll_offset_x, 0.0f, max_x);
	self.scroll_offset = math::clamp(self.scroll_offset, 0.0f, max_y);
	elem.place_child(0, { -self.scroll_offset_x, -self.scroll_offset });

	elem.clips = true;
	elem.clip_radii = self.radii;

	if (viewport.x != self.painted_viewport.x || viewport.y != self.painted_viewport.y
		|| self.scroll_offset != self.painted_offset)
	{
		self.painted_viewport = viewport;
		self.painted_offset = self.scroll_offset;
		repaint_trees(elem.children[0]);
	}

	bool show_v = max_y > 0.0f;
	bool show_h = self.horizontal && max_x > 0.0f;
	float corner = show_v && show_h ? THUMB_WIDTH + THUMB_MARGIN : 0.0f;

	Element* vthumb_elem = elem.children[1];
	ScrollThumb* vthumb = vthumb_elem.widget_as(ScrollThumb);
	vthumb_elem.ignores_pointer = !show_v;
	if (vthumb.visible != show_v)
	{
		vthumb.visible = show_v;
		vthumb_elem.request_paint();
	}
	float vtrack = math::max(viewport.y - 2 * THUMB_MARGIN - corner, 0.0f);
	float vlen = show_v ? math::clamp(vtrack * (viewport.y / content.y), THUMB_MIN, vtrack) : 0.0f;
	elem.layout_child(1, cui::tight({ show_v ? THUMB_WIDTH : 0.0f, vlen }));

	if (elem.children.len() >= 3)
	{
		Element* hthumb_elem = elem.children[2];
		ScrollThumb* hthumb = hthumb_elem.widget_as(ScrollThumb);
		hthumb_elem.ignores_pointer = !show_h;
		if (hthumb.visible != show_h)
		{
			hthumb.visible = show_h;
			hthumb_elem.request_paint();
		}
		float htrack = math::max(viewport.x - 2 * THUMB_MARGIN - corner, 0.0f);
		float hlen = show_h ? math::clamp(htrack * (viewport.x / content.x), THUMB_MIN, htrack) : 0.0f;
		elem.layout_child(2, cui::tight({ hlen, show_h ? THUMB_WIDTH : 0.0f }));
	}

	self.place_thumb(elem, viewport, max_y);
	return viewport;
}

<*
 Positions the scrollbar thumb(s) from the current scroll offsets.

 @param elem : `The Scroll element.`
 @param viewport : `The size of the viewport, in pixels.`
 @param max_scroll : `The vertical overflow: content height minus viewport height.`
 @require elem.children.len() >= 2 : `The thumb is mounted by Scroll.layout, which must run first.`
*>
fn void Scroll.place_thumb(&self, Element* elem, Vec2 viewport, float max_scroll)
{
	float max_x = self.horizontal ? math::max(self.content_extent_x - viewport.x, 0.0f) : 0.0f;
	float corner = max_scroll > 0.0f && max_x > 0.0f ? THUMB_WIDTH + THUMB_MARGIN : 0.0f;

	Element* vthumb = elem.children[1];
	float vtrack = math::max(viewport.y - 2 * THUMB_MARGIN - corner, 0.0f);
	float vtravel = math::max(vtrack - vthumb.size.y, 0.0f);
	float vy = THUMB_MARGIN + (max_scroll > 0.0f ? vtravel * (self.scroll_offset / max_scroll) : 0.0f);
	vthumb.offset = { viewport.x - THUMB_WIDTH - THUMB_MARGIN, vy };

	if (elem.children.len() >= 3)
	{
		Element* hthumb = elem.children[2];
		float htrack = math::max(viewport.x - 2 * THUMB_MARGIN - corner, 0.0f);
		float htravel = math::max(htrack - hthumb.size.x, 0.0f);
		float hx = THUMB_MARGIN + (max_x > 0.0f ? htravel * (self.scroll_offset_x / max_x) : 0.0f);
		hthumb.offset = { hx, viewport.y - THUMB_WIDTH - THUMB_MARGIN };
	}
}

<*
 Clamps and applies scroll offsets without relayout.

 @param elem : `The Scroll element.`
 @param x : `Requested horizontal offset in pixels.`
 @param y : `Requested vertical offset in pixels.`
*>
fn void Scroll.set_scroll(&self, Element* elem, float x, float y)
{
	if (elem.children.len() < 2) return;
	float max_x = self.horizontal ? math::max(self.content_extent_x - elem.size.x, 0.0f) : 0.0f;
	float max_y = self.no_vertical ? 0.0f : math::max(self.content_extent - elem.size.y, 0.0f);
	float nx = math::clamp(x, 0.0f, max_x);
	float ny = math::clamp(y, 0.0f, max_y);
	if (nx == self.scroll_offset_x && ny == self.scroll_offset) return;

	self.scroll_offset_x = nx;
	self.scroll_offset = ny;
	self.painted_offset = ny;
	elem.children[0].set_offset({ -nx, -ny });
	repaint_trees(elem.children[0]);
	self.place_thumb(elem, elem.size, max_y);
}

<*
 Scrolls minimally so `target` sits inside this viewport with `margin` padding.

 @param elem : `The Scroll element.`
 @param target : `Descendant element to reveal.`
 @param margin : `Inner margin in pixels.`
*>
fn void Scroll.scroll_into_view(&self, Element* elem, Element* target, float margin = 8.0f)
{
	if (target == null || elem.size.x <= 0.0f || elem.size.y <= 0.0f) return;
	Vec2 rel = target.absolute - elem.absolute;
	float nx = self.scroll_offset_x;
	float ny = self.scroll_offset;

	if (!self.no_vertical)
	{
		if (rel.y < margin)
		{
			ny += rel.y - margin;
		}
		else if (rel.y + target.size.y > elem.size.y - margin)
		{
			ny += (rel.y + target.size.y) - (elem.size.y - margin);
		}
	}
	if (self.horizontal)
	{
		if (rel.x < margin)
		{
			nx += rel.x - margin;
		}
		else if (rel.x + target.size.x > elem.size.x - margin)
		{
			nx += (rel.x + target.size.x) - (elem.size.x - margin);
		}
	}
	self.set_scroll(elem, nx, ny);
}

fn void Scroll.on_child_focused(&self, Element* elem, Element* target) @dynamic
{
	self.scroll_into_view(elem, target);
}

<*
 Moves the content on wheel events (including horizontal wheel and Shift+wheel
 when `horizontal` is true). At limits, leaves the event unconsumed so an
 enclosing Scroll can take over.

 @param elem : `The element this widget is attached to.`
 @param event : `The mouse event; only SCROLL is handled.`
 @return `True when the wheel moved this Scroll.`
*>
fn bool Scroll.on_mouse(&self, Element* elem, MouseEvent event) @dynamic
{
	if (event.kind != MouseEventKind.SCROLL) return false;
	float step = self.step > 0 ? self.step : SCROLL_STEP_DEFAULT;

	float dx = event.scroll_x;
	float dy = event.scroll;
	if (self.horizontal && dx == 0.0f && event.mods.shift)
	{
		dx = dy;
		dy = 0.0f;
	}

	float max_x = self.horizontal ? math::max(self.content_extent_x - elem.size.x, 0.0f) : 0.0f;
	float max_y = self.no_vertical ? 0.0f : math::max(self.content_extent - elem.size.y, 0.0f);
	float tx = self.horizontal ? math::clamp(self.scroll_offset_x - dx * step, 0.0f, max_x) : self.scroll_offset_x;
	float ty = self.no_vertical ? self.scroll_offset : math::clamp(self.scroll_offset - dy * step, 0.0f, max_y);
	if (tx == self.scroll_offset_x && ty == self.scroll_offset) return false;

	self.set_scroll(elem, tx, ty);
	return true;
}

// ---------------------------------------------------------------------------

<*
 A click callback. It receives the Ui the button is rendered in — the framework
 passes the ui of the button element automatically, so the callback carries no
 app-threaded context yet can still reach the rest of the tree, the way a Flutter
 callback reaches other widgets through its BuildContext:

 `fn void reset_clicked(Ui* ui) {`
 `    ui.@modify(Dial; d) { d.value = 0; };   // resolve once, mutate, repaint`
 `}`
*>
alias OnClick = fn void(Ui* ui);

// A click handed the clicked element: one handler for many buttons, which can
// find where it was pressed (`Element.ancestor`, an id, a parent).
alias OnPress = fn void(Element* button);

<*
 A clickable rect with hover and press styles.

 Also the worked example of the Widget event callbacks: `on_hover` / `on_mouse`
 mutate state and `request_paint`; `on_click` fires when a left press is released
 inside, and `on_hover` also asks for the hand. And of a widget with no
 `layout` at all: the `size` field sizes it and children fill it.
*>
struct Button (Widget)
{
	Vec2 size; // per axis: 0 = fill the available space
	RectStyle style;
	RectStyle hover_style; // used while hovered, if its color alpha > 0
	RectStyle press_style; // used while held, if its color alpha > 0
	OnClick on_click; // optional; called on click-release inside
	OnPress on_press; // optional; the same, handed the button's element
	bool hovered;
	bool held;

	<*
	 Text drawn centred in the button, or empty for a bare rect.

	 Here rather than as a nested `Label` because centring one would take a
	 container of its own, and because a label inside a button is not decoration
	 sitting on top of it — it is what the button says, and the two are never
	 styled or sized apart. Borrowed, like every other string in a widget: it
	 must outlive the element.
	*>
	String label;
	TextStyle label_style;
}

<*
 Draws the rect in the style matching the current state: press, then hover, then
 the base style (a state style counts as set when its color alpha is above zero),
 and the label centred on top of it.

 @param elem : `The element this widget is attached to.`
 @param painter : `The painter to draw into, in element-local coordinates.`
*>
fn void Button.paint(&self, Element* elem, Painter* painter) @dynamic
{
	if (elem.size.x <= 0.0f || elem.size.y <= 0.0f) return;
	RectStyle base = self.style;
	RectStyle hover = self.hover_style;
	RectStyle press = self.press_style;
	TextStyle label_style = self.label_style;

	bool style_unset = ((Vec4)base.color).w == 0.0f && base.border_width == 0.0f && base.texture == cui::NO_TEXTURE;
	bool label_unset = self.label.len > 0 && (((Vec4)label_style.color).w == 0.0f || label_style.size == 0.0f || label_style.font == 0);
	if (style_unset || label_unset)
	{
		if (try theme = theme_of(elem))
		{
			if (style_unset)
			{
				Vec4 r = theme.radii();
				base = {
					.color = theme.control,
					.border_color = theme.border,
					.border_width = 1.0f,
					.border_radius = r,
				};
				if (((Vec4)hover.color).w == 0.0f)
				{
					hover = {
						.color = theme.hover,
						.border_color = theme.border,
						.border_width = 1.0f,
						.border_radius = r,
					};
				}
				if (((Vec4)press.color).w == 0.0f)
				{
					press = {
						.color = theme.active,
						.border_color = theme.accent,
						.border_width = 1.0f,
						.border_radius = r,
					};
				}
			}
			if (((Vec4)label_style.color).w == 0.0f) label_style.color = theme.text;
			if (label_style.size == 0.0f) label_style.size = theme.base_text_size();
			if (label_style.font == 0) label_style.font = theme.font;
		}
	}

	RectStyle style = base;
	if (self.held && ((Vec4)press.color).w > 0)
	{
		style = press;
	}
	else if (self.hovered && ((Vec4)hover.color).w > 0)
	{
		style = hover;
	}
	painter.rect({ 0, 0 }, elem.size, style);
	paint_focus_ring(elem, painter, style.border_radius);

	if (self.label.len == 0) return;

	Vec2 text = elem.ui.text.measure(label_style.font, self.label, label_style.size);
	painter.text((elem.size - text) * 0.5f, self.label, label_style);
}

<*
 Sizes to the label plus its padding when the button has one and no explicit
 size, so a row of buttons is as wide as its words rather than as wide as the
 widest guess. A `size` component that was set wins, per axis — the size-field
 convention, unchanged.

 @param elem : `The element this widget is attached to.`
 @param constraints : `The size range offered by the parent.`
*>
fn Vec2 Button.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	Vec2 own = self.size;
	if (self.label.len > 0)
	{
		FontId font = self.label_style.font;
		float text_size = self.label_style.size;
		if (font == 0 || text_size == 0.0f)
		{
			if (try theme = theme_of(elem))
			{
				if (font == 0) font = theme.font;
				if (text_size == 0.0f) text_size = theme.base_text_size();
			}
		}
		Vec2 text = elem.ui.text.measure(font, self.label, text_size);
		if (own.x == 0.0f) own.x = text.x + BUTTON_LABEL_PAD.x * 2.0f;
		if (own.y == 0.0f) own.y = text.y + BUTTON_LABEL_PAD.y * 2.0f;
	}
	own = constraints.fill(own);

	// The same loose pass a widget with no `layout` of its own would have got, so
	// adding this method did not change what children do inside a Button.
	elem.layout_children(cui::loose(own));
	return own;
}

<*
 Space around a label that is sizing its own button: enough that the text is not
 touching the border at either edge, and the same on every button so a row of
 them lines up.
*>
const Vec2 BUTTON_LABEL_PAD = { 14.0, 7.0 };

fn void Button.mount(&self, Element* elem) @dynamic
{
	elem.focusable = true;
}

fn bool Button.on_key(&self, Element* elem, KeyEvent event) @dynamic
{
	if (!event.down) return false;
	if (event.key != Key.RETURN && event.key != Key.KP_RETURN && event.key != Key.SPACE) return false;
	if (self.on_click) self.on_click(elem.ui);
	if (self.on_press) self.on_press(elem);
	return true;
}

<*
 Tracks hover state and repaints.

 @param elem : `The element this widget is attached to.`
 @param entered : `True when the pointer entered, false when it left.`
*>
fn void Button.on_hover(&self, Element* elem, bool entered) @dynamic
{
	self.hovered = entered;
	if (entered) elem.set_cursor(Cursor.POINTING_HAND);
	elem.request_paint();
}

<*
 Tracks the held state and fires `on_click` when a left press is released inside
 the button. Consuming the press captures the pointer, so a drag out and back
 still resolves correctly.

 @param elem : `The element this widget is attached to.`
 @param event : `The mouse event.`
 @return `True when the event was consumed (any left press or release).`
*>
fn bool Button.on_mouse(&self, Element* elem, MouseEvent event) @dynamic
{
	switch (event.kind)
	{
		case PRESS:
			if (event.button != MouseButton.LEFT) return false;
			self.held = true;
			elem.request_paint();
			return true; // consuming the press captures the pointer
		case RELEASE:
			if (event.button != MouseButton.LEFT || !self.held) return false;
			self.held = false;
			elem.request_paint();
			bool inside = elem.contains_local(event.pos);
			if (inside && self.on_click) self.on_click(elem.ui);
			if (inside && self.on_press) self.on_press(elem);
			return true;
		default:
			return false;
	}
}

// ---------------------------------------------------------------------------

<*
 A toggle callback, carrying the state the box is in **after** the click.

 `fn void rig_toggled(Ui* ui, bool on) { ui.inherit(App)!!.with_rig = on; }`
*>
alias OnToggle = fn void(Ui* ui, bool checked);
alias OnToggleElem = fn void(Element* elem, bool checked);
// A row, an option or an item, by its index.
alias OnIndex = fn void(Ui* ui, usz index);
alias OnIndexElem = fn void(Element* elem, usz index);
// Typed text, a submitted line or a chosen path.
alias OnText = fn void(Ui* ui, String text);
alias OnTextElem = fn void(Element* elem, String text);

<*
 How a Checkbox is drawn.

 The MenuStyle convention: a zero `box` means "use DEFAULT_CHECKBOX_STYLE
 wholesale", and a partly filled style is not merged field by field.
*>
struct CheckboxStyle
{
	Color color; // the square, unticked
	Color hover_color; // ... under the pointer
	Color checked_color; // ... ticked
	Color mark; // the tick drawn inside it
	Color text_color;
	Vec4 border_radius;
	FontId font; // 0 = the first loaded font
	float text_size;
	float box; // side of the square; 0 = the whole style defaults
	float gap; // between the square and the label
}

const CheckboxStyle DEFAULT_CHECKBOX_STYLE = {
	.color = { 0.20, 0.22, 0.28, 1.0 },
	.hover_color = { 0.28, 0.31, 0.40, 1.0 },
	.checked_color = { 0.95, 0.60, 0.20, 1.0 },
	.mark = { 0.05, 0.06, 0.09, 1.0 },
	.text_color = { 0.92, 0.93, 0.95, 1.0 },
	.border_radius = { 4.0, 4.0, 4.0, 4.0 },
	.text_size = 14.0,
	.box = 16.0,
	.gap = 8.0,
};

fn CheckboxStyle CheckboxStyle.resolved(self)
{
	return self.box > 0 ? self : DEFAULT_CHECKBOX_STYLE;
}

<*
 Returns this style when `box > 0`, otherwise the watched `Theme` style or
 `DEFAULT_CHECKBOX_STYLE`.

 @param elem : `The element querying the style.`
*>
fn CheckboxStyle CheckboxStyle.resolved_for(self, Element* elem)
{
	if (self.box > 0) return self;
	if (try theme = theme_of(elem)) return theme.checkbox_style();
	return DEFAULT_CHECKBOX_STYLE;
}

<*
 A tick box with its label beside it: the boolean sibling of Button.

 `@node((Checkbox) { .label = "Export rig", .checked = true, .on_change = &rig_toggled });`

 **The box flips itself and then says so.** `on_change` is told the new state
 rather than asked for it, and the widget has already repainted by the time the
 callback runs. That is what makes a tick respond to the click that made it,
 without the caller having to rebuild the subtree around it — cui has no
 mechanism that would do that on its own. A caller keeping the answer somewhere
 of its own passes it back in as `checked` the next time the panel is built, and
 that copy wins.

 **Only the box and the label are clickable**, not the width they were offered:
 the widget sizes itself to its own ink unless `size` says otherwise, so a tick
 in a wide Column does not turn the empty half of the row into a target.
*>
struct Checkbox (Widget)
{
	String label; // borrowed; must outlive the element, as every widget's string must
	bool checked;
	OnToggle on_change; // optional; called after the flip, with the new state
	OnToggleElem on_change_elem; // optional; same, handed this checkbox's element
	CheckboxStyle style;
	Vec2 size; // per axis: 0 = wrap the box and the label
	bool hovered;
	bool held;
}

fn Vec2 Checkbox.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	CheckboxStyle s = self.style.resolved_for(elem);

	Vec2 own = self.size;
	if (own.x == 0.0f || own.y == 0.0f)
	{
		Vec2 text = self.label.len > 0 ? elem.ui.text.measure(s.font, self.label, s.text_size) : (Vec2) { 0, 0 };
		if (own.x == 0.0f) own.x = s.box + (self.label.len > 0 ? s.gap + text.x : 0.0f);
		if (own.y == 0.0f) own.y = math::max(s.box, text.y);
	}
	return constraints.constrain(own);
}

fn void Checkbox.paint(&self, Element* elem, Painter* painter) @dynamic
{
	CheckboxStyle s = self.style.resolved_for(elem);

	// Centred in whatever height the row ended up at, so a tick beside a taller
	// label does not sit on its baseline.
	float top = (elem.size.y - s.box) * 0.5f;

	Color fill = s.color;
	if (self.checked)
	{
		fill = s.checked_color;
	}
	else if (self.hovered)
	{
		fill = s.hover_color;
	}
	painter.rect({ 0, top }, { s.box, s.box }, { .color = fill, .border_radius = s.border_radius });

	if (self.checked) painter.icon({ s.box * 0.5f, top + s.box * 0.5f }, s.box, icons::CHECK, s.mark);
	paint_focus_ring(elem, painter, s.border_radius);

	if (self.label.len == 0) return;
	Vec2 text = elem.ui.text.measure(s.font, self.label, s.text_size);
	painter.text(
		{ s.box + s.gap, (elem.size.y - text.y) * 0.5f },
		self.label,
		{
			.font = s.font,
			.size = s.text_size,
			.color = s.text_color,
		}
	);
}

fn void Checkbox.mount(&self, Element* elem) @dynamic
{
	elem.focusable = true;
}

fn bool Checkbox.on_key(&self, Element* elem, KeyEvent event) @dynamic
{
	if (!event.down) return false;
	if (event.key != Key.RETURN && event.key != Key.KP_RETURN && event.key != Key.SPACE) return false;
	self.checked = !self.checked;
	elem.request_paint();
	if (self.on_change) self.on_change(elem.ui, self.checked);
	if (self.on_change_elem) self.on_change_elem(elem, self.checked);
	return true;
}

fn void Checkbox.on_hover(&self, Element* elem, bool entered) @dynamic
{
	self.hovered = entered;
	if (entered) elem.set_cursor(Cursor.POINTING_HAND);
	elem.request_paint();
}

<*
 Flips on a left press released inside, the way Button fires.

 @return `True for any left press or release: consuming the press captures the pointer, so a drag out and back still resolves.`
*>
fn bool Checkbox.on_mouse(&self, Element* elem, MouseEvent event) @dynamic
{
	switch (event.kind)
	{
		case PRESS:
			if (event.button != MouseButton.LEFT) return false;
			self.held = true;
			return true;
		case RELEASE:
			if (event.button != MouseButton.LEFT || !self.held) return false;
			self.held = false;

			bool inside = elem.contains_local(event.pos);
			if (!inside) return true;

			self.checked = !self.checked;
			elem.request_paint();
			if (self.on_change) self.on_change(elem.ui, self.checked);
			if (self.on_change_elem) self.on_change_elem(elem, self.checked);
			return true;
		default:
			return false;
	}
}

<*
 A line of SDF text, sized by its font metrics: width = the kerned
 advance of the string, height = ascent - descent. Load a font first with
 `Ui.load_font`; see `cui::TextStyle` for the field semantics.

 ui.@node((Label){ .text = "Hello", .size = 20, .color = { 1, 1, 1, 1 } })

 A label is **transparent to the pointer**: it is decoration, and its rect is
 usually much larger than the ink in it. Overlay one on a viewport or put one
 inside a Button and the clicks, hover and cursor go to what is underneath, as
 they would in Flutter. Wrap it in a Button (or any widget with `on_mouse`) to
 make text clickable.

 Text wider than the label is offered runs past its edge unless `overflow`
 says otherwise: ELLIPSIS cuts it to one line ending in "…", WRAP breaks it onto
 as many lines as it takes and the label grows down to hold them.

 ui.@node((Label){ .text = long_text, .overflow = WRAP, .color = { 1, 1, 1, 1 } })
*>
struct Label (Widget)
{
	String text; // borrowed; must outlive the element (a literal is ideal)
	FontId font; // from Ui.load_font; 0 = the first loaded font (or Theme.font)
	float size; // em size in px; 0 uses Theme.text_size or cui::DEFAULT_TEXT_SIZE
	Color color; // text color — zero falls back to Theme.text when provided
	TextOverflow overflow; // past the offered width: VISIBLE (default), ELLIPSIS or WRAP
	float outline_width; // SDF outline thickness in px; 0 = none
	Color outline_color; // SDF outline color
	Vec2 shadow_offset; // drop shadow offset in px
	Color shadow_color; // drop shadow color; alpha 0 = none
}

// Text is decoration, and decoration must not eat the clicks meant for what it
// labels: without this a caption over a viewport wins the hit test (deepest
// rect containing the point) and becomes a dead zone, because events bubble to
// parents and never to the sibling underneath.
fn void Label.mount(&self, Element* elem) @dynamic
{
	elem.ignores_pointer = true;
}

<*
 Sizes the label to its measured text, cut or wrapped to the offered width
 when `overflow` asks for it.

 @param elem : `The element this widget is attached to.`
 @param constraints : `The size range offered by the parent.`
 @return `The measured text size, clamped to the constraints.`
*>
fn Vec2 Label.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	FontId font = self.font;
	float text_size = self.size;
	if (font == 0 || text_size == 0.0f)
	{
		if (try theme = theme_of(elem))
		{
			if (font == 0) font = theme.font;
			if (text_size == 0.0f) text_size = theme.base_text_size();
		}
	}
	return constraints.constrain(
		elem.ui.text.measure_box(font, self.text, text_size, constraints.max.x, self.overflow));
}

<*
 Paints the line at the element origin.

 @param elem : `The element this widget is attached to.`
 @param painter : `The painter collecting this element's drawings.`
*>
fn void Label.paint(&self, Element* elem, Painter* painter) @dynamic
{
	if (elem.size.x <= 0.0f || elem.size.y <= 0.0f) return;
	FontId font = self.font;
	float text_size = self.size;
	Color color = self.color;
	if (font == 0 || text_size == 0.0f || ((Vec4)color).w == 0.0f)
	{
		if (try theme = theme_of(elem))
		{
			if (font == 0) font = theme.font;
			if (text_size == 0.0f) text_size = theme.base_text_size();
			if (((Vec4)color).w == 0.0f) color = theme.text;
		}
	}
	painter.text_box(
		{ 0, 0 },
		self.text,
		{
			.font = font,
			.size = text_size,
			.color = color,
			.outline_width = self.outline_width,
			.outline_color = self.outline_color,
			.shadow_offset = self.shadow_offset,
			.shadow_color = self.shadow_color,
		},
		elem.size.x,
		self.overflow
	);
}

// ---------------------------------------------------------------------------

<*
 Answers the text a `LiveLabel` shows now, allocated with `mem`; the label
 takes it over. An empty answer is never freed, so "" may be a literal.
*>
alias LiveTextFn = fn String(Element* elem);

<*
 A Label whose text is asked for again every frame, so a readout — a clock,
 a status line — follows changing state without its parent rebuilding. Only a
 changed text repaints, so a readout that is not changing stays idle.

 `@node((LiveLabel) { .text_of = &clock_text, .size = { 92, 24 }, .color = DIM });`

 `size` follows the size-field convention: a set component is that many
 pixels, a zero component fills what the parent offers.
*>
struct LiveLabel (Widget)
{
	LiveTextFn text_of;
	Vec2 size;
	FontId font;
	float text_size; // em size in px; 0 uses Theme.text_size or cui::DEFAULT_TEXT_SIZE
	Color color;
	TextOverflow overflow; // handed to the Label; see Label.overflow
	float outline_width;
	Color outline_color;
	Vec2 shadow_offset;
	Color shadow_color;
	String shown; // owned; what the Label child is showing
}

<*
 Ask for the text again and swap it in when it changed.

 @return `True when the text changed.`
*>
fn bool LiveLabel.refresh(&self, Element* elem)
{
	String next = self.text_of(elem);
	if (next == self.shown)
	{
		if (next.len > 0) next.free(mem);
		return false;
	}
	if (elem.children.len() > 0) elem.children[0].widget_as(Label).text = next;
	if (self.shown.len > 0) self.shown.free(mem);
	self.shown = next;
	return true;
}

fn Element* LiveLabel.build(&self, Element* elem) @dynamic
{
	if (self.shown.len == 0) self.refresh(elem);
	return @subtree(elem.ui)
	{
		@node(
			(Label) {
				.text = self.shown,
				.font = self.font,
				.size = self.text_size,
				.color = self.color,
				.overflow = self.overflow,
				.outline_width = self.outline_width,
				.outline_color = self.outline_color,
				.shadow_offset = self.shadow_offset,
				.shadow_color = self.shadow_color,
			}
		);
	};
}

fn void LiveLabel.update(&self, Element* elem, float dt) @dynamic
{
	if (self.refresh(elem) && elem.children.len() > 0) elem.children[0].request_paint();
}

fn void LiveLabel.unmount(&self, Element* elem) @dynamic
{
	if (self.shown.len > 0) self.shown.free(mem);
	self.shown = { };
}

// ---------------------------------------------------------------------------

<*
 Reactive label whose `text_of` callback runs during `layout` (inside
 `Ui.@watching`), so calling `elem.watch(T)` inside `text_of` invalidates the
 label automatically on `ui.invalidate(T)` with zero per-frame polling.

 `text_of` returns a heap-allocated `String` (`mem`) that `WatchLabel` owns;
 an empty literal `""` is never freed.
*>
struct WatchLabel (Widget)
{
	LiveTextFn text_of;
	FontId font;
	float size; // em size in px; 0 uses Theme.text_size or cui::DEFAULT_TEXT_SIZE
	Color color; // zero falls back to Theme.text when provided
	TextOverflow overflow;
	float outline_width;
	Color outline_color;
	Vec2 shadow_offset;
	Color shadow_color;
	String shown; // owned; freed on replace and unmount when len > 0
}

fn void WatchLabel.mount(&self, Element* elem) @dynamic
{
	elem.ignores_pointer = true;
}

<*
 Evaluates `text_of` under the layout watch scope, frees any previous string if
 changed, schedules a repaint even when width is unchanged, and returns the
 measured text box.

 @param elem : `The element this widget is attached to.`
 @param constraints : `The size range offered by the parent.`
 @return `The measured text size, clamped to constraints.`
*>
fn Vec2 WatchLabel.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	if (self.text_of)
	{
		String next = self.text_of(elem);
		if (next != self.shown)
		{
			if (self.shown.len > 0) self.shown.free(mem);
			self.shown = next;
			elem.request_paint();
		}
		else if (next.len > 0)
		{
			next.free(mem);
		}
	}

	FontId font = self.font;
	float text_size = self.size;
	if (font == 0 || text_size == 0.0f)
	{
		if (try theme = theme_of(elem))
		{
			if (font == 0) font = theme.font;
			if (text_size == 0.0f) text_size = theme.base_text_size();
		}
	}
	return constraints.constrain(
		elem.ui.text.measure_box(font, self.shown, text_size, constraints.max.x, self.overflow)
	);
}

<*
 Paints the cached string with optional theme fallback, outline, and shadow.

 @param elem : `The element this widget is attached to.`
 @param painter : `The painter collecting this element's drawings.`
*>
fn void WatchLabel.paint(&self, Element* elem, Painter* painter) @dynamic
{
	if (elem.size.x <= 0.0f || elem.size.y <= 0.0f) return;
	FontId font = self.font;
	float text_size = self.size;
	Color color = self.color;
	if (font == 0 || text_size == 0.0f || ((Vec4)color).w == 0.0f)
	{
		if (try theme = theme_of(elem))
		{
			if (font == 0) font = theme.font;
			if (text_size == 0.0f) text_size = theme.base_text_size();
			if (((Vec4)color).w == 0.0f) color = theme.text;
		}
	}
	painter.text_box(
		{ 0, 0 },
		self.shown,
		{
			.font = font,
			.size = text_size,
			.color = color,
			.outline_width = self.outline_width,
			.outline_color = self.outline_color,
			.shadow_offset = self.shadow_offset,
			.shadow_color = self.shadow_color,
		},
		elem.size.x,
		self.overflow
	);
}

fn void WatchLabel.unmount(&self, Element* elem) @dynamic
{
	if (self.shown.len > 0) self.shown.free(mem);
	self.shown = { };
}

// ---------------------------------------------------------------------------

<*
 Spring-animated single-child wrapper driving `set_transform` (and optionally
 `set_opacity`) while waking `ON_DEMAND` loops only until settled.
*>
struct Animated (Widget)
{
	Vec2 offset; // target translation offset in px
	float scale; // target uniform scale (<= 0 means 1.0)
	float rotation; // target rotation in radians
	float opacity; // target opacity when `animate_opacity` is true
	bool animate_opacity;
	float stiffness; // 0 = Spring default
	float damping; // 0 = Spring default

	bool initialized;
	Spring sx;
	Spring sy;
	Spring sscale;
	Spring srot;
	Spring sop;
}

fn void Animated.apply(&self, Element* elem)
{
	float sc = self.sscale.value;
	Vec2 half = elem.size * 0.5f;
	Matrix4f m = matrix::IDENTITY4
		.translate({ self.sx.value + half.x, self.sy.value + half.y, 0.0f })
		.rotate_z(self.srot.value)
		.scale({ sc, sc, 1.0f })
		.translate({ -half.x, -half.y, 0.0f });
	elem.set_transform(m);
	if (self.animate_opacity) elem.set_opacity(self.sop.value);
}

<*
 Immediately snaps all animated springs to the current target fields.

 @param elem : `The Animated element.`
*>
fn void Animated.snap(&self, Element* elem)
{
	float target_scale = self.scale > 0.0f ? self.scale : 1.0f;
	self.sx.snap(self.offset.x);
	self.sy.snap(self.offset.y);
	self.sscale.snap(target_scale);
	self.srot.snap(self.rotation);
	self.sop.snap(math::clamp(self.opacity, 0.0f, 1.0f));
	self.initialized = true;
	self.apply(elem);
}

fn void Animated.update(&self, Element* elem, float dt) @dynamic
{
	if (!self.initialized)
	{
		self.snap(elem);
		return;
	}
	self.sx.stiffness = self.stiffness;
	self.sx.damping = self.damping;
	self.sy.stiffness = self.stiffness;
	self.sy.damping = self.damping;
	self.sscale.stiffness = self.stiffness;
	self.sscale.damping = self.damping;
	self.srot.stiffness = self.stiffness;
	self.srot.damping = self.damping;
	self.sop.stiffness = self.stiffness;
	self.sop.damping = self.damping;

	self.sx.target = self.offset.x;
	self.sy.target = self.offset.y;
	self.sscale.target = self.scale > 0.0f ? self.scale : 1.0f;
	self.srot.target = self.rotation;
	if (self.animate_opacity) self.sop.target = math::clamp(self.opacity, 0.0f, 1.0f);

	bool moving = false;
	if (self.sx.step(dt)) moving = true;
	if (self.sy.step(dt)) moving = true;
	if (self.sscale.step(dt)) moving = true;
	if (self.srot.step(dt)) moving = true;
	if (self.animate_opacity && self.sop.step(dt)) moving = true;

	if (moving)
	{
		self.apply(elem);
		elem.ui.request_frame();
	}
}

// ---------------------------------------------------------------------------
// Utility widgets: Empty, Builder, Center, Constrained, Clickable

<*
 Zero-size, pointer-transparent placeholder leaf for conditional slots in a
 `@tree` body.
*>
struct Empty (Widget)
{
	char _placeholder; // C3 forbids zero-sized structs
}

<*
 Marks the element transparent to pointer hit testing.

 @param elem : `The element this widget is attached to.`
*>
fn void Empty.mount(&self, Element* elem) @dynamic
{
	elem.ignores_pointer = true;
}

<*
 Returns zero size clamped to the incoming constraints.

 @param elem : `The element this widget is attached to.`
 @param constraints : `The size range offered by the parent.`
 @return `Zero clamped to constraints.`
*>
fn Vec2 Empty.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	return constraints.constrain({ 0.0f, 0.0f });
}

<*
 Function signature for `Builder`. Returning `null` builds an empty `{0, 0}` element.
*>
alias WidgetBuilder = fn Element*(Element* elem);

<*
 Stateless composite wrapper backed by a plain builder function, avoiding
 single-use `struct Foo (Widget) { char unused; }` boilerplate.
*>
struct Builder (Widget)
{
	WidgetBuilder build_fn;
}

<*
 Calls `build_fn(elem)` if set, or returns `null` to render nothing.

 @param elem : `The element this widget is attached to.`
 @return `The built subtree root, or null.`
*>
fn Element* Builder.build(&self, Element* elem) @dynamic
{
	return self.build_fn ? self.build_fn(elem) : null;
}

<*
 Fills the offered space (unless `size` fixes an axis) and centers its single
 child within it.
*>
struct Center (Widget)
{
	Vec2 size; // per axis: 0 = fill the available space
}

<*
 Lays the single child out loosely inside `own` and places it at the center.

 @param elem : `The element this widget is attached to.`
 @param constraints : `The size range offered by the parent.`
 @return `The resolved outer size.`
*>
fn Vec2 Center.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	Vec2 own = constraints.fill(self.size);
	if (elem.children.len() > 0)
	{
		Vec2 child = elem.layout_child(0, cui::loose(own));
		elem.place_child(0, align_in(own, child, CrossAlign.CENTER, CrossAlign.CENTER));
	}
	return own;
}

<*
 Imposes extra minimum and/or maximum bounds around a single child while
 staying inside incoming constraints.
*>
struct Constrained (Widget)
{
	Vec2 min_size; // 0 = no extra minimum on that axis
	Vec2 max_size; // 0 = no extra maximum on that axis
}

<*
 Clamps incoming constraints with `min_size` / `max_size`, lays out the single
 child at `{0, 0}`, and returns the clamped size.

 @param elem : `The element this widget is attached to.`
 @param constraints : `The size range offered by the parent.`
 @return `The clamped child size, or clamped inner minimum when empty.`
*>
fn Vec2 Constrained.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	float min_x = math::max(constraints.min.x, self.min_size.x);
	float min_y = math::max(constraints.min.y, self.min_size.y);
	float max_x = self.max_size.x > 0.0f ? math::min(constraints.max.x, self.max_size.x) : constraints.max.x;
	float max_y = self.max_size.y > 0.0f ? math::min(constraints.max.y, self.max_size.y) : constraints.max.y;
	max_x = math::max(max_x, constraints.min.x);
	max_y = math::max(max_y, constraints.min.y);
	min_x = math::min(min_x, max_x);
	min_y = math::min(min_y, max_y);
	Constraints inner = { .min = { min_x, min_y }, .max = { max_x, max_y } };
	if (elem.children.len() == 0) return constraints.constrain(inner.min);
	Vec2 child = elem.layout_child(0, inner);
	elem.place_child(0, { 0.0f, 0.0f });
	return constraints.constrain(child);
}

<*
 Single-child passthrough wrapper providing left click, right click, double
 click, hover cursor, and keyboard activation (`Enter` / `Space`).
*>
struct Clickable (Widget)
{
	OnClick on_click;
	OnPress on_press;
	OnPress on_right_click;
	OnPress on_double_click;
	Cursor cursor; // DEFAULT resolves to POINTING_HAND
	bool disabled;
	bool hovered;
	bool held;
	bool right_held;
}

<*
 Marks the element focusable when enabled.

 @param elem : `The element this widget is attached to.`
*>
fn void Clickable.mount(&self, Element* elem) @dynamic
{
	elem.focusable = !self.disabled;
}

<*
 Passes constraints straight through to the single child at `{0, 0}`.

 @param elem : `The element this widget is attached to.`
 @param constraints : `The size range offered by the parent.`
 @return `The child size clamped to constraints.`
*>
fn Vec2 Clickable.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	return elem.layout_passthrough(constraints);
}

<*
 Tracks hover state and applies the configured cursor (defaulting to `POINTING_HAND`).

 @param elem : `The element this widget is attached to.`
 @param entered : `True when the pointer entered, false when it left.`
*>
fn void Clickable.on_hover(&self, Element* elem, bool entered) @dynamic
{
	self.hovered = entered;
	if (entered)
	{
		Cursor want = self.cursor != Cursor.DEFAULT ? self.cursor : Cursor.POINTING_HAND;
		elem.set_cursor(self.disabled ? Cursor.DEFAULT : want);
	}
	else
	{
		elem.set_cursor(Cursor.DEFAULT);
	}
}

<*
 Handles left/right click and double-click gestures, consuming presses to capture
 until release.

 @param elem : `The element this widget is attached to.`
 @param event : `The mouse event.`
 @return `True when the event was consumed.`
*>
fn bool Clickable.on_mouse(&self, Element* elem, MouseEvent event) @dynamic
{
	if (self.disabled)
	{
		if (event.button == MouseButton.LEFT)
		{
			if (event.kind == MouseEventKind.RELEASE) self.held = false;
			return event.kind == MouseEventKind.PRESS || event.kind == MouseEventKind.RELEASE;
		}
		if (event.button == MouseButton.RIGHT && self.on_right_click != null)
		{
			if (event.kind == MouseEventKind.RELEASE) self.right_held = false;
			return event.kind == MouseEventKind.PRESS || event.kind == MouseEventKind.RELEASE;
		}
		return false;
	}
	switch (event.kind)
	{
		case PRESS:
			if (event.button == MouseButton.LEFT)
			{
				self.held = true;
				if (event.clicks >= 2 && self.on_double_click) self.on_double_click(elem);
				return true;
			}
			if (event.button == MouseButton.RIGHT && self.on_right_click != null)
			{
				self.right_held = true;
				return true;
			}
			return false;
		case RELEASE:
			if (event.button == MouseButton.LEFT && self.held)
			{
				self.held = false;
				if (elem.contains_local(event.pos))
				{
					if (self.on_click) self.on_click(elem.ui);
					if (self.on_press) self.on_press(elem);
				}
				return true;
			}
			if (event.button == MouseButton.RIGHT && self.right_held)
			{
				self.right_held = false;
				if (elem.contains_local(event.pos) && self.on_right_click) self.on_right_click(elem);
				return true;
			}
			return false;
		default:
			return false;
	}
}

<*
 Activates `on_click` / `on_press` on `Enter` or `Space` when focused and enabled.

 @param elem : `The element this widget is attached to.`
 @param event : `The key edge event.`
 @return `True when the key activated this clickable.`
*>
fn bool Clickable.on_key(&self, Element* elem, KeyEvent event) @dynamic
{
	if (self.disabled || !event.down) return false;
	if (event.key != Key.RETURN && event.key != Key.KP_RETURN && event.key != Key.SPACE) return false;
	if (self.on_click) self.on_click(elem.ui);
	if (self.on_press) self.on_press(elem);
	return true;
}