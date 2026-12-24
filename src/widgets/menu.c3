<*
 Menus: an application menu bar with dropdowns, a standalone dropdown selector,
 and the popup panel they both draw their lists on.

 Everything here is composed from the Widget interface like any app widget —
 nothing in the core knows what a menu is. The one mechanism worth naming is how
 a dropdown escapes its parent's rect: hit testing recurses into children
 without clipping to the parent (see Ui.hit_test_element), so an open menu's
 subtree simply contains elements bigger than the bar — the panel below it, and
 a window-sized catcher that turns any click elsewhere into "close". No overlay
 layer, no second tree. What decides that it is drawn OVER what it overlaps is
 `Element.raised`, set while a list is open: the subtree paints and hit-tests
 after its siblings and nothing else moves.

 Data (Menu, MenuItem) is borrowed, like Label.text: the arrays must outlive the
 widget, and module-level constants are the intended shape.
*>
module cui::widgets;
import std::math;

import cui;
import cui::icons;

<*
 One look shared by MenuBar and Select. Pass a complete style or none at all: a
 zero `bar_height` means "use DEFAULT_MENU_STYLE wholesale", and a partially
 filled style is not merged field-by-field.
*>
struct MenuStyle
{
	Color bar_color; // menu bar background
	Color bar_border; // the 1px line under the bar
	Color panel_color; // dropdown background
	Color panel_border;
	Color hover_color; // behind the hovered title, item or option
	Color open_color; // behind the title whose menu is open
	Color text_color;
	Color dim_color; // shortcuts and disabled items
	FontId font; // 0 = the first loaded font
	float text_size;
	float bar_height; // 0 = the whole style defaults
	float item_height;
	float pad_x; // horizontal padding inside titles and items
}

const MenuStyle DEFAULT_MENU_STYLE = {
	.bar_color = { 0.13, 0.14, 0.18, 1.0 },
	.bar_border = { 0.28, 0.30, 0.38, 1.0 },
	.panel_color = { 0.16, 0.17, 0.22, 1.0 },
	.panel_border = { 0.28, 0.30, 0.38, 1.0 },
	.hover_color = { 0.28, 0.31, 0.40, 1.0 },
	.open_color = { 0.22, 0.24, 0.31, 1.0 },
	.text_color = { 0.92, 0.93, 0.95, 1.0 },
	.dim_color = { 0.55, 0.58, 0.66, 1.0 },
	.text_size = 14.0,
	.bar_height = 28.0,
	.item_height = 26.0,
	.pad_x = 12.0,
};

// Left gutter inside an item row where the check mark lives; labels start after
// it, so checked and unchecked items line up.
const float CHECK_GUTTER = 24.0;

// Least width a dropdown panel takes, however short its labels — a two-item
// menu the width of "Cut" reads as a glitch, not a menu.
const float PANEL_MIN_W = 168.0;

const float SEPARATOR_H  = 9.0;
const float PANEL_PAD_Y  = 5.0;
const float POPUP_SHADOW = 14.0;

// The longest search query a searchable Select keeps; further keystrokes stop
// narrowing rather than grow an unbounded buffer.
const usz SELECT_QUERY_MAX = 64;

// The gap a dropdown list leaves to the edge of its screen. Past what fits in
// the roomier side of the head, the list scrolls in place instead of spilling
// off the top or bottom.
const float SELECT_LIST_MARGIN = 12.0;

// The search field's own vertical padding and the gap around it in its row —
// shared by the field's style and the height the list budgets for it.
const float SELECT_SEARCH_PAD_Y  = 5.0;
const float SELECT_SEARCH_MARGIN = 6.0;

fn MenuStyle MenuStyle.resolved(self)
{
	return self.bar_height > 0 ? self : DEFAULT_MENU_STYLE;
}

<*
 Returns this style when `bar_height > 0`, otherwise the watched `Theme` style
 or `DEFAULT_MENU_STYLE`.

 @param elem : `The element querying the style.`
*>
fn MenuStyle MenuStyle.resolved_for(self, Element* elem)
{
	if (self.bar_height > 0) return self;
	if (try theme = theme_of(elem)) return theme.menu_style();
	return DEFAULT_MENU_STYLE;
}

<*
 The live state of a dropdown entry, polled through MenuItem.state whenever the
 dropdown is (re)built — so a check mark set by a keyboard shortcut is already
 right the next time the menu opens, without anyone pushing updates into menu
 data.
*>
bitstruct MenuItemFlags : char
{
	bool checked;
	bool disabled;
}

<*
 Polled state for one item, called when its dropdown is built. Reach the app
 through `ui.inherit`, the same way OnClick handlers do.
*>
alias MenuQuery = fn MenuItemFlags(Ui* ui);

<*
 One dropdown entry. `on_select` receives the Ui, like Button.on_click — the
 handler reaches the app through `ui.inherit`. When `state` is set it overrides
 the two bools each time the dropdown opens; without it they are read as-is.

 A `separator` entry is a divider and every other field is ignored.
*>
struct MenuItem
{
	String label; // borrowed; must outlive the widget
	String shortcut; // displayed right-aligned and dim; purely a reminder
	OnClick on_select;
	MenuQuery state;
	bool checked;
	bool disabled;
	bool separator;
}

<*
 One title on the bar and the items under it.
*>
struct Menu
{
	String title; // borrowed; must outlive the widget
	MenuItem[] items; // borrowed
}

// ---------------------------------------------------------------------------
// PopupPanel — the chrome under any floating list.

<*
 The usual popup panel: fill, a 1 px border, rounded corners and the popup shadow.
*>
fn PopupPanel popup_panel(Color fill, Color border, Vec4 radii)
{
	return {
		.style = { .color = fill, .border_width = 1.0, .border_color = border, .border_radius = radii },
		.insets = { 0.0, PANEL_PAD_Y, 0.0, PANEL_PAD_Y },
		.shadow = POPUP_SHADOW,
		.shadow_color = DIALOG_SHADOW_COLOR,
	};
}

<*
 A floating panel: background, border, drop shadow, insets around one child,
 sized to that child. MenuBar and Select put their lists on one; a dialog or a
 tooltip would use the same widget.

 It consumes clicks on its own chrome (padding, separator gaps): a popup is
 above whatever is behind it, and a click that hits its background must not fall
 through to a close-catcher underneath and dismiss the popup mid-aim.
*>
struct PopupPanel (Widget)
{
	RectStyle style;
	Insets insets;
	float shadow; // blur in px; 0 = no shadow
	Color shadow_color;
}

fn Vec2 PopupPanel.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	// Deliberately unconstrained, like OutsideCatcher below: a popup floats over
	// the layout rather than participating in it, and the anchor it hangs off —
	// a Select's head, a menu bar's strip — is usually far smaller than the
	// list. Clamping to the anchor's constraints is how a dropdown's rows end
	// up zero-height. The panel takes exactly content + insets, wherever it is.
	float w    = self.insets.left + self.insets.right;
	float h    = self.insets.top + self.insets.bottom;
	Vec2 child = { 0, 0 };
	if (elem.children.len() > 0)
	{
		child = elem.layout_child(0, cui::loose({ cui::UNBOUNDED, cui::UNBOUNDED }));
		elem.place_child(0, { self.insets.left, self.insets.top });
	}
	return { child.x + w, child.y + h };
}

fn void PopupPanel.paint(&self, Element* elem, Painter* painter) @dynamic
{
	if (self.shadow > 0)
	{
		painter.rect_shadow({ 0, 0 }, elem.size, self.shadow, self.shadow_color, self.style.border_radius);
	}
	painter.rect({ 0, 0 }, elem.size, self.style);
}

fn bool PopupPanel.on_mouse(&self, Element* elem, MouseEvent event) @dynamic
{
	return event.kind == MouseEventKind.PRESS || event.kind == MouseEventKind.RELEASE;
}

<*
 One action row for a cursor popup or another free-floating menu. Unlike the
 internal MenuItemRow it has no MenuBar to close: the callback owns dismissal,
 which lets the same row live in a Dialog popup, an AreaHost overlay, or any
 other floating surface.
*>
struct PopupMenuItem (Widget)
{
	MenuItem item;
	MenuStyle style;
	float width; // 0 = the ordinary popup menu minimum
	bool hovered;
}

fn Vec2 PopupMenuItem.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	MenuStyle s = self.style.resolved_for(elem);
	return constraints.constrain({ self.width > 0 ? self.width : PANEL_MIN_W, s.item_height });
}

<*
 One menu row: the hover pill, the tick, the label and its dim shortcut. Shared
 by popup menus and the menu bar's dropdowns.
*>
fn void paint_menu_row(Element* elem, Painter* painter, MenuItem item, MenuStyle s, bool hovered)
{
	if (hovered && !item.disabled)
	{
		painter.rect({ 2, 0 }, { elem.size.x - 4, elem.size.y }, { .color = s.hover_color, .border_radius = { 4.0, 4.0, 4.0, 4.0 } });
	}
	Color ink = item.disabled ? s.dim_color : s.text_color;
	if (item.checked) painter.icon({ 12.5f, elem.size.y * 0.5f }, 14, icons::CHECK, ink);
	Vec2 measured = elem.ui.text.measure(s.font, item.label, s.text_size);
	float text_y = (elem.size.y - measured.y) * 0.5f;
	painter.text({ CHECK_GUTTER, text_y }, item.label, { .font = s.font, .size = s.text_size, .color = ink });
	if (item.shortcut.len > 0)
	{
		Vec2 hint = elem.ui.text.measure(s.font, item.shortcut, s.text_size);
		painter.text({ elem.size.x - s.pad_x - hint.x, text_y }, item.shortcut, { .font = s.font, .size = s.text_size, .color = s.dim_color });
	}
}

<*
 A menu row's hover: lit, with the pointing hand unless disabled — a disabled
 row asks for nothing, leaving the panel's own arrow.
*>
fn void hover_menu_row(Element* elem, MenuItem item, bool* hovered, bool entered)
{
	*hovered = entered;
	if (entered && !item.disabled) elem.set_cursor(Cursor.POINTING_HAND);
	elem.request_paint();
}

fn void PopupMenuItem.paint(&self, Element* elem, Painter* painter) @dynamic => paint_menu_row(elem, painter, self.item, self.style.resolved_for(elem), self.hovered);
fn void PopupMenuItem.on_hover(&self, Element* elem, bool entered) @dynamic => hover_menu_row(elem, self.item, &self.hovered, entered);

fn bool PopupMenuItem.on_mouse(&self, Element* elem, MouseEvent event) @dynamic
{
	if (event.button != MouseButton.LEFT) return false;
	if (event.kind == MouseEventKind.PRESS) return true;
	if (event.kind != MouseEventKind.RELEASE) return false;
	bool inside = elem.contains_local(event.pos);
	if (inside && !self.item.disabled && self.item.on_select) self.item.on_select(elem.ui);
	return true;
}

// ---------------------------------------------------------------------------
// MenuBar

<*
 An application menu bar: a row of titles, one dropdown open at a time.

 A composite. Closed, it builds just the row of titles; open, it builds a
 window-filling Stack holding the titles row and the dropdown panel — and that
 Stack is itself the click-catcher: a press anywhere that no title or item
 claims bubbles to MenuBar.on_mouse, which closes the menu and consumes the
 press. So while a menu is open the rest of the window is dead, exactly like a
 native menu, and the click that dismisses it does not also act on what it
 landed on. Titles stay live above the catcher, which is what makes clicking
 another title switch menus, and hovering one slide over, Blender-style.

 The element reports the BAR's size from layout — {available width, bar height}
 — never the built subtree's. The open-state subtree is window-sized, and an
 element that big would win every hit test everywhere even while closed.

 The dropdown is placed against the bar's screen (`Element.media`), not simply
 hung under its title: a bar inside a pane too short for the whole menu slides
 it up over itself rather than letting the last items fall off the pane's
 bottom edge, where a clipping pane would cut them off.

 Keys: ESC closes an open menu; everything else is declined so it bubbles past
 the bar to whatever the app keeps its shortcuts on.

 Ids for tests and tooling: every title and item element is stamped with its own
 title/label via with_id, so `ui.find_id("Undo")` resolves while its menu is
 open.
*>
struct MenuBar (Widget)
{
	Menu[] menus; // borrowed
	MenuStyle style;
	usz open; // 0 = closed, else 1-based index into menus

	// The press that opened the current dropdown, until its release arrives. A
	// dropdown with no room below the bar is placed over the bar (see
	// `Media.drop`), which can leave a row sitting exactly under that press —
	// and the release would then choose it, so the click that opened the menu
	// would pick from it in the same gesture. The position is kept because the
	// OTHER way to use a menu is press, drag onto an item, release: that one
	// still has to select, and what tells them apart is whether the pointer
	// moved.
	bool arming;
	Vec2 armed_at;
}

// How far the pointer may drift and the release still count as part of the
// click that opened the menu rather than a drag onto an item.
const float MENU_ARM_SLOP = 4.0;

fn Element* MenuBar.build(&self, Element* elem) @dynamic
{
	MenuStyle s = self.style.resolved_for(elem);
	Ui* ui      = elem.ui;

	// Over whatever the bar sits above while a dropdown is down — see
	// `Element.raised`.
	elem.raised = self.open != 0;

	if (self.open == 0 || self.open > self.menus.len)
	{
		return @subtree(ui)
		{
			build_title_row(ui, elem, self.menus, s);
		};
	}

	Menu menu = self.menus[self.open - 1];

	// The dropdown sits under its own title: accumulate the widths of the
	// titles before it, the same measure the titles size themselves with.
	float panel_x = 0;
	foreach (i, m : self.menus)
	{
		if ((usz)i + 1 == self.open) break;
		panel_x += ui.text.measure(s.font, m.title, s.text_size).x + 2 * s.pad_x;
	}

	// Uniform row width: the widest label + shortcut decides for the panel. The
	// height comes out of the same pass — the rows are laid out below, but where
	// the panel goes has to be decided before it is built.
	float row_w   = PANEL_MIN_W;
	float panel_h = 2 * PANEL_PAD_Y;
	foreach (item : menu.items)
	{
		if (item.separator)
		{
			panel_h += SEPARATOR_H;
			continue;
		}
		panel_h += s.item_height;
		float w = CHECK_GUTTER + ui.text.measure(s.font, item.label, s.text_size).x + 2 * s.pad_x;
		if (item.shortcut.len > 0) w += ui.text.measure(s.font, item.shortcut, s.text_size).x + s.pad_x;
		row_w = math::max(row_w, w);
	}

	// Under its title, but on the screen the bar is on: in a pane short enough
	// that the whole menu will not fit below the bar, it slides up over the bar
	// rather than running off the bottom edge and being clipped there.
	Vec2 panel_at = elem.media()
		.drop(
			{ elem.absolute.x + panel_x, elem.absolute.y },
			s.bar_height,
			{ row_w, panel_h },
		) - elem.absolute;

	return @subtree(ui)
	{
		@tree((Stack) { }) // fills the window: the click-catcher
		{
			build_title_row(ui, elem, self.menus, s);

			@tree(
				popup_panel(s.panel_color, s.panel_border, { 0.0, 0.0, 6.0, 6.0 })
			)
			{
				@tree((Column) { })
				{
					foreach (item : menu.items)
					{
						if (item.separator)
						{
							@node((MenuSeparator) { .style = s, .size = { row_w, SEPARATOR_H } });
							continue;
						}
						MenuItem live = item;
						if (live.state)
						{
							MenuItemFlags flags = live.state(ui);
							live.checked = flags.checked;
							live.disabled = flags.disabled;
						}
						@node((MenuItemRow) { .item = live, .style = s, .width = row_w, .bar = elem })
							.with_id(live.label);
					}
				};
			}.set_offset(panel_at);
		};
	};
}

<*
 The titles row, shared by both build shapes so the bar looks identical open and
 closed.
*>
fn void build_title_row(Ui* ui, Element* bar, Menu[] menus, MenuStyle s) @private
{
	@tree((Row) { .size = { 0, s.bar_height } })
	{
		foreach (i, menu : menus)
		{
			@node((MenuTitle) { .title = menu.title, .style = s, .index = (usz)i + 1, .bar = bar }).with_id(menu.title);
		}
	};
}

fn Vec2 MenuBar.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	if (elem.children.len() > 0)
	{
		elem.layout_child(0, cui::loose(constraints.max));
		elem.place_child(0, { 0, 0 });
	}
	return constraints.constrain({ constraints.max.x, self.style.resolved_for(elem).bar_height });
}

<*
 The bar strip itself — the built subtree draws everything else. Having a paint
 means request_paint no longer routes to request_build, so open/close always
 goes through request_build explicitly (the titles and items do).
*>
fn void MenuBar.paint(&self, Element* elem, Painter* painter) @dynamic
{
	MenuStyle s = self.style.resolved_for(elem);
	painter.rect({ 0, 0 }, elem.size, { .color = s.bar_color });
	painter.rect({ 0, elem.size.y - 1 }, { elem.size.x, 1 }, { .color = s.bar_border });
}

<*
 Dismisses the open dropdown, if there is one. Safe to call when nothing is
 open, and safe from a handler inside the subtree it condemns.

 Public for the app that puts controls of its own on the bar: those sit *above*
 the bar in the tree, so their clicks never reach the catcher, and without this
 the dropdown would hang over the action they just ran.

 @param elem : `The bar's element — the one that rebuilds.`
*>
fn void MenuBar.close(&self, Element* elem)
{
	if (self.open == 0) return;
	self.open = 0;
	elem.request_build();
}

<*
 The close-on-click-elsewhere half of being a menu: any press that bubbles this
 far was on the open catcher (or the bare bar strip), so nothing more specific
 wanted it.
*>
fn bool MenuBar.on_mouse(&self, Element* elem, MouseEvent event) @dynamic
{
	if (event.kind != MouseEventKind.PRESS) return false;
	self.close(elem);
	return true;
}

fn bool MenuBar.on_key(&self, Element* elem, KeyEvent event) @dynamic
{
	if (self.open != 0 && event.down && event.key == Key.ESCAPE)
	{
		self.close(elem);
		return true;
	}
	return false;
}

<*
 One title on the bar. Internal — MenuBar builds these.

 Press toggles its own menu. Hover, while any menu is open, switches to this one
 without a click; the released element under the pointer is rebuilt, hover
 re-enters the fresh title, and the highlight carries over.
*>
struct MenuTitle (Widget)
{
	String title;
	MenuStyle style;
	usz index; // 1-based, matching MenuBar.open
	Element* bar; // the MenuBar element, to reach and rebuild it
	bool hovered;
}

fn Vec2 MenuTitle.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	Vec2 text = elem.ui.text.measure(self.style.font, self.title, self.style.text_size);
	return constraints.constrain({ text.x + 2 * self.style.pad_x, self.style.bar_height });
}

fn void MenuTitle.paint(&self, Element* elem, Painter* painter) @dynamic
{
	MenuStyle s  = self.style;
	bool is_open = self.bar.widget_as(MenuBar).open == self.index;
	if (is_open || self.hovered)
	{
		painter.rect(
			{ 1, 2 },
			{ elem.size.x - 2, elem.size.y - 4 },
			{
				.color = is_open ? s.open_color : s.hover_color,
				.border_radius = { 4.0, 4.0, 4.0, 4.0 },
			}
		);
	}
	Vec2 text = elem.ui.text.measure(s.font, self.title, s.text_size);
	painter.text(
		{ s.pad_x, (elem.size.y - text.y) * 0.5f },
		self.title,
		{
			.font = s.font,
			.size = s.text_size,
			.color = s.text_color,
		}
	);
}

fn void MenuTitle.on_hover(&self, Element* elem, bool entered) @dynamic
{
	self.hovered = entered;
	if (entered) elem.set_cursor(Cursor.POINTING_HAND);
	MenuBar* bar = self.bar.widget_as(MenuBar);
	if (entered && bar.open != 0 && bar.open != self.index)
	{
		bar.open = self.index;
		self.bar.request_build();
		return; // this element is condemned; the rebuilt title repaints anyway
	}
	elem.request_paint();
}

fn bool MenuTitle.on_mouse(&self, Element* elem, MouseEvent event) @dynamic
{
	switch (event.kind)
	{
		case PRESS:
			if (event.button != MouseButton.LEFT) return false;
			MenuBar* bar = self.bar.widget_as(MenuBar);
			bool opening = bar.open != self.index;
			bar.open = opening ? self.index : 0;
			bar.arming = opening;
			bar.armed_at = event.absolute;
			self.bar.request_build();
			return true;
		case RELEASE:
			return event.button == MouseButton.LEFT;
		default:
			return false;
	}
}

<*
 One dropdown entry. Internal — MenuBar builds these with the polled flags
 already folded in.
*>
struct MenuItemRow (Widget)
{
	MenuItem item;
	MenuStyle style;
	float width;
	Element* bar;
	bool hovered;
}

fn Vec2 MenuItemRow.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	return constraints.constrain({ self.width, self.style.item_height });
}

fn void MenuItemRow.paint(&self, Element* elem, Painter* painter) @dynamic => paint_menu_row(elem, painter, self.item, self.style, self.hovered);
fn void MenuItemRow.on_hover(&self, Element* elem, bool entered) @dynamic => hover_menu_row(elem, self.item, &self.hovered, entered);

fn bool MenuItemRow.on_mouse(&self, Element* elem, MouseEvent event) @dynamic
{
	switch (event.kind)
	{
		case PRESS:
			// Consumed even when disabled: a dead item still must not close the
			// menu by letting the press fall through to the catcher.
			return event.button == MouseButton.LEFT;
		case RELEASE:
			if (event.button != MouseButton.LEFT) return false;
			MenuBar* bar = self.bar.widget_as(MenuBar);

			// The release belonging to the press that opened this dropdown, with
			// the pointer still where it was: the user has clicked the title, not
			// chosen an item, and only a panel placed over its own bar can put a
			// row under that press at all. Swallowed, so the menu stays open.
			bool arming = bar.arming;
			Vec2 drift = event.absolute - bar.armed_at;
			bar.arming = false;
			if (arming && math::abs(drift.x) <= MENU_ARM_SLOP && math::abs(drift.y) <= MENU_ARM_SLOP) return true;

			bool inside = elem.contains_local(event.pos);
			if (inside && !self.item.disabled)
			{
				if (self.item.on_select) self.item.on_select(elem.ui);
				bar.open = 0;
				self.bar.request_build();
			}
			return true;
		default:
			return false;
	}
}

<*
 A divider between item groups. Internal.
*>
struct MenuSeparator (Widget)
{
	MenuStyle style;
	Vec2 size; // sized by the field convention: the dropdown sets row width × SEPARATOR_H
}

fn void MenuSeparator.paint(&self, Element* elem, Painter* painter) @dynamic
{
	float y = elem.size.y * 0.5f;
	painter.rect(
		{ self.style.pad_x, y },
		{ elem.size.x - 2 * self.style.pad_x, 1 },
		{
			.color = self.style.bar_border,
		}
	);
}

// ---------------------------------------------------------------------------
// Select — a dropdown chooser.

<*
 A dropdown selector: a button showing the current option; open, a popup list
 of all of them. The chosen index lives on the widget, and `on_change` fires
 with it — reach the app through `ui.inherit`, as everywhere in this file.

 Same escape-the-rect trick as MenuBar, with one wrinkle: a Select sits at an
 arbitrary place in the tree, so its close-catcher reaches the window origin by
 offsetting itself by -elem.absolute — a value from the previous emit, so it can
 be one frame stale. That is invisible in practice (the Select has not moved
 between the click that opened it and the next frame), and it is the price of a
 popup with no overlay layer in the core.

 Because it sits anywhere, the list is placed against the screen rather than
 simply hung below the head: near the bottom edge it opens upwards instead. See
 `Media.drop`.

 While open the element sets `Element.raised`, so the popup paints and
 hit-tests after everything beside it — the field under a dropdown in the same
 form is covered by it rather than the other way round. The raise carries up the
 ancestors (`Element.raise_path`), so a chooser buried in a Row inside a Column
 still comes out over the rows below it; floors keep their order, since a raised
 branch stays in place among the other raised ones.
*>
struct Select (Widget)
{
	String[] options; // borrowed
	usz selected;
	OnIndex on_change;
	OnIndexElem on_change_elem;
	MenuStyle style;
	float width; // 0 = size to the widest option
	bool open;
	bool searchable; // an open list carries a filter field above it

	// The live filter text, typed into the search field and read by the option
	// list. A fixed buffer rather than a DString so the widget owns no heap to
	// free when a parent rebuild replaces it — searches are short, and an
	// overlong one simply stops narrowing.
	QueryBuffer search;
}

// The current filter text, as the option list reads it.
fn String Select.query(&self) => self.search.str();

// Replace the filter text; anything past the buffer is dropped.
fn void Select.set_query(&self, String text) => self.search.set(text);

// The height the open list budgets for the search field: one line plus the
// field's padding and the margin around it. Matches MenuSearch.layout.
fn float Select.search_row_height(&self, Ui* ui, MenuStyle s)
{
	float line = ui.text.measure(s.font, "Mg", s.text_size).y;
	return line + 2 * SELECT_SEARCH_PAD_Y + 2 * SELECT_SEARCH_MARGIN;
}

fn float Select.head_width(&self, Ui* ui, MenuStyle s)
{
	if (self.width > 0) return self.width;
	float widest = 0;
	foreach (option : self.options)
	{
		widest = math::max(widest, ui.text.measure(s.font, option, s.text_size).x);
	}
	return widest + 2 * s.pad_x + 16.0f; // 16 = room for the chevron
}

fn Element* Select.build(&self, Element* elem) @dynamic
{
	MenuStyle s    = self.style.resolved_for(elem);
	Ui* ui         = elem.ui;
	float w        = self.head_width(ui, s);
	usz pick       = self.selected < self.options.len ? self.selected : self.options.len - 1;
	String current = self.options.len > 0 ? self.options[pick] : "";

	// Over the fields beside it while the list is down, and back in its own slot
	// when it is not. Here rather than in `layout` because this is the method
	// that runs when `open` changes.
	elem.raised = self.open;

	if (!self.open)
	{
		return @subtree(ui)
		{
			@node((SelectHead) { .text = current, .style = s, .width = w });
		};
	}

	// Below the head, or above it when the list is taller than the room left
	// under it — a chooser near the bottom of the screen opens upwards instead
	// of off the edge. Local coordinates, so the head's own position comes back
	// out of the absolute answer.
	// 
	// The list is capped to the room on the roomier side of the head and its
	// options ride a Scroll, so a long list (a rig with dozens of clips) scrolls
	// in place rather than running off the screen. The optional search field
	// takes a fixed strip above the scroll.
	float item_h    = s.item_height;
	float content_h = (float)self.options.len * item_h;
	float search_h  = self.searchable ? self.search_row_height(ui, s) : 0.0f;

	Media m          = elem.media();
	float room_below = m.origin.y + m.size.y - (elem.absolute.y + item_h);
	float room_above = elem.absolute.y - m.origin.y;
	float room       = math::max(room_below, room_above) - SELECT_LIST_MARGIN;
	float overhead   = 2 * PANEL_PAD_Y + search_h;
	float max_list_h = math::max(room - overhead, item_h);
	float list_h     = math::min(content_h, max_list_h);

	// Reveal the current option when the whole list does not fit and no filter is
	// narrowing it — opening a 40-clip list on the one that is bound beats opening
	// it at the top every time.
	float initial_scroll = 0.0f;
	if (self.search.len == 0 && content_h > list_h)
	{
		float target = (float)pick * item_h - (list_h - item_h) * 0.5f;
		initial_scroll = math::clamp(target, 0.0f, content_h - list_h);
	}

	Vec2 list_size = { w, list_h + overhead };
	Vec2 list_at   = m.drop(elem.absolute, item_h, list_size) - elem.absolute;

	return @subtree(ui)
	{
		@tree((Stack) { .size = { w, item_h } })
		{
			// Seen through any zoom above the Select — one on a node editor's
			// card still covers the whole window.
			Vec4 window = elem.window_box();
			@node((OutsideCatcher) { .host = elem, .on_outside = &select_closed, .size = { window.z - window.x, window.w - window.y } })
				.set_offset({ window.x, window.y });
			@node((SelectHead) { .text = current, .style = s, .width = w });
			@tree(
				popup_panel(s.panel_color, s.panel_border, { 0.0, 0.0, 6.0, 6.0 })
			)
			{
				@tree((Column) { })
				{
					if (self.searchable)
					{
						@node((MenuSearch) { .host = elem, .query = &self.search, .style = s, .width = w });
					}
					@tree((Scroll) { .size = { w, list_h }, .scroll_offset = initial_scroll })
					{
						@node((SelectOptions) { .host = elem, .style = s, .width = w });
					};
				};
			}.set_offset(list_at);
		};
	};
}

<*
 The head is inert; presses on it bubble here. Toggling from the composite
 rather than the head means the same press that opens also closes.
*>
fn bool Select.on_mouse(&self, Element* elem, MouseEvent event) @dynamic
{
	switch (event.kind)
	{
		case PRESS:
			if (event.button != MouseButton.LEFT) return false;
			self.open = !self.open;
			if (self.open) self.search.len = 0; // each open starts an unfiltered list
			elem.request_build();
			return true;
		case RELEASE:
			return event.button == MouseButton.LEFT;
		default:
			return false;
	}
}

<*
 Dismisses the open list, if there is one. Safe to call when nothing is open.

 The same service `MenuBar.close` provides, and public for the same reason: a
 Select's click catcher is placed against the window, so a pane that clips its
 subtree leaves the list hanging when the press lands outside the pane. An app
 that puts one inside a clipped region needs a way to say "close whatever is
 open" from wherever the press did land.

 @param elem : `The Select's element — the one that rebuilds.`
*>
fn void Select.close(&self, Element* elem)
{
	if (!self.open) return;
	self.open = false;
	elem.request_build();
}

fn bool Select.on_key(&self, Element* elem, KeyEvent event) @dynamic
{
	if (!self.open || !event.down || event.key != Key.ESCAPE) return false;
	self.close(elem);
	return true;
}

<*
 The closed face of a Select: box, current text, chevron. Internal, and inert —
 its clicks are the composite's.
*>
struct SelectHead (Widget)
{
	String text;
	MenuStyle style;
	float width;
	bool hovered;
}

fn Vec2 SelectHead.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	return constraints.constrain({ self.width, self.style.item_height });
}

fn void SelectHead.paint(&self, Element* elem, Painter* painter) @dynamic
{
	MenuStyle s = self.style;
	painter.rect(
		{ 0, 0 },
		elem.size,
		{
			.color = self.hovered ? s.hover_color : s.open_color,
			.border_width = 1.0,
			.border_color = s.panel_border,
			.border_radius = { 5.0, 5.0, 5.0, 5.0 },
		}
	);
	Vec2 text = elem.ui.text.measure(s.font, self.text, s.text_size);
	painter.text(
		{ s.pad_x, (elem.size.y - text.y) * 0.5f },
		self.text,
		{
			.font = s.font,
			.size = s.text_size,
			.color = s.text_color,
		}
	);

	painter.icon({ elem.size.x - s.pad_x - 3.0f, elem.size.y * 0.5f }, 16, icons::CHEVRON_DOWN, s.dim_color);
}

fn void SelectHead.on_hover(&self, Element* elem, bool entered) @dynamic
{
	self.hovered = entered;
	if (entered) elem.set_cursor(Cursor.POINTING_HAND);
	elem.request_paint();
}

<*
 One option in an open Select. Internal.
*>
struct SelectOption (Widget)
{
	String text;
	MenuStyle style;
	float width;
	usz index;
	bool chosen;
	Element* host; // the Select element
	bool hovered;
}

fn Vec2 SelectOption.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	return constraints.constrain({ self.width, self.style.item_height });
}

fn void SelectOption.paint(&self, Element* elem, Painter* painter) @dynamic
{
	MenuStyle s = self.style;
	if (self.hovered)
	{
		painter.rect(
			{ 2, 0 },
			{ elem.size.x - 4, elem.size.y },
			{
				.color = s.hover_color,
				.border_radius = { 4.0, 4.0, 4.0, 4.0 },
			}
		);
	}
	if (self.chosen)
	{
		painter.circle({ 12.0, elem.size.y * 0.5f }, 2.5f, { .color = s.text_color });
	}
	Vec2 text = elem.ui.text.measure(s.font, self.text, s.text_size);
	painter.text(
		{ CHECK_GUTTER, (elem.size.y - text.y) * 0.5f },
		self.text,
		{
			.font = s.font,
			.size = s.text_size,
			.color = s.text_color,
		}
	);
}

fn void SelectOption.on_hover(&self, Element* elem, bool entered) @dynamic
{
	self.hovered = entered;
	if (entered) elem.set_cursor(Cursor.POINTING_HAND);
	elem.request_paint();
}

fn bool SelectOption.on_mouse(&self, Element* elem, MouseEvent event) @dynamic
{
	switch (event.kind)
	{
		case PRESS:
			return event.button == MouseButton.LEFT;
		case RELEASE:
			if (event.button != MouseButton.LEFT) return false;
			bool inside = elem.contains_local(event.pos);
			if (inside)
			{
				Select* select = self.host.widget_as(Select);
				select.selected = self.index;
				select.close(self.host);
				if (select.on_change) select.on_change(elem.ui, self.index);
				if (select.on_change_elem) select.on_change_elem(self.host, self.index);
			}
			return true;
		default:
			return false;
	}
}

fn void select_closed(Element* host) @local => host.widget_as(Select).close(host);

<*
 The click-anywhere-else surface under an open popup: a press on it closes the
 popup, and the press goes no further. Its layout answers with `size` (or what
 it is offered, or the window), ignoring the constraints: an overlay pretending
 the tree has an overlay layer, walked back to the window origin by its host.
*>
struct OutsideCatcher (Widget)
{
	Element* host; // the popup's owner
	OnPress on_outside; // handed `host`, on the press
	Vec2 size; // zero = the space offered, or the window when that is unbounded
	bool swallow_all; // also take scrolls and every other event but moves
}

fn Vec2 OutsideCatcher.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	if (self.size.x > 0) return self.size;
	return constraints.max.x < cui::UNBOUNDED ? constraints.max : elem.ui.size;
}

fn bool OutsideCatcher.on_mouse(&self, Element* elem, MouseEvent event) @dynamic
{
	if (event.kind == MouseEventKind.PRESS && self.on_outside) self.on_outside(self.host);
	if (event.kind == MouseEventKind.PRESS || event.kind == MouseEventKind.RELEASE) return true;
	return self.swallow_all && event.kind != MouseEventKind.MOVE;
}

<*
 A popup's search text, kept on the widget that owns the popup.
*>
struct QueryBuffer
{
	char[SELECT_QUERY_MAX] buf;
	usz len;
}

fn String QueryBuffer.str(&self) => (String)self.buf[:self.len];

// Replace the text; anything past the buffer is dropped.
fn void QueryBuffer.set(&self, String text)
{
	self.len = text.len < SELECT_QUERY_MAX ? text.len : SELECT_QUERY_MAX;
	self.buf[:self.len] = text[:self.len];
}

<*
 The filter strip at the top of a searchable popup. It owns a TextField and,
 each frame, copies what has been typed into its host's `query`.

 Kept beside the list rather than inside it on purpose: a keystroke rebuilds the
 list, and a field inside it would be torn down on every character, losing its
 focus and caret.
*>
struct MenuSearch (Widget)
{
	Element* host;
	QueryBuffer* query; // the host's
	OnPress on_change; // handed `host` after the query changed; may be null
	MenuStyle style;
	float width;
	String placeholder; // empty = "Search"
	bool focused; // whether the field has been handed the keyboard yet
}

// The search field, dressed to sit inside the dropdown panel.
fn TextFieldStyle select_search_style(MenuStyle s)
{
	return {
		.background = { 0.12, 0.13, 0.17, 1.0 },
		.border = s.panel_border,
		.border_focused = { 0.95, 0.60, 0.20, 1.0 },
		.text = s.text_color,
		.placeholder = s.dim_color,
		.caret = s.text_color,
		.selection = { 0.95, 0.60, 0.20, 0.35 },
		.border_width = 1.0,
		.border_radius = { 4, 4, 4, 4 },
		.padding = { 8.0, SELECT_SEARCH_PAD_Y },
		.text_size = s.text_size - 1.0f,
		.caret_width = 1.0,
	};
}

fn Element* MenuSearch.build(&self, Element* elem) @dynamic
{
	return @subtree(elem.ui)
	{
		@node((TextField) { .placeholder = self.placeholder.len > 0 ? self.placeholder : "Search", .style = select_search_style(self.style) });
	};
}

fn Vec2 MenuSearch.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	Vec2 field = elem.layout_child(0, cui::loose({ self.width - 2 * SELECT_SEARCH_MARGIN, cui::UNBOUNDED }));
	elem.place_child(0, { SELECT_SEARCH_MARGIN, SELECT_SEARCH_MARGIN });
	return { self.width, field.y + 2 * SELECT_SEARCH_MARGIN };
}

fn void MenuSearch.update(&self, Element* elem, float dt) @dynamic
{
	if (elem.children.len() == 0) return;
	Element* field = elem.children[0];
	// Take the keyboard the first tick, so typing narrows at once.
	if (!self.focused)
	{
		field.request_focus();
		self.focused = true;
	}
	String typed = field.widget_as(TextField).value();
	if (typed == self.query.str()) return;
	self.query.set(typed);
	if (self.on_change) self.on_change(self.host);
}

<*
 The scrolling list of a Select's options, narrowed to those matching its query.
 Internal. Rebuilt on its own — apart from the search field above it — the frame
 the query changes, so filtering never disturbs the field's focus.
*>
struct SelectOptions (Widget)
{
	Element* host; // the Select element
	MenuStyle style;
	float width;
	char[SELECT_QUERY_MAX] shown_query; // the query this build was made for
	usz shown_len;
	bool built;
}

fn Element* SelectOptions.build(&self, Element* elem) @dynamic
{
	Select* select = self.host.widget_as(Select);
	foreach (usz i, char c : select.search.str()) self.shown_query[i] = c;
	self.shown_len = select.search.len;
	self.built = true;

	String q = select.query();
	return @subtree(elem.ui)
	{
		@tree((Column) { })
		{
			usz matches = 0;
			foreach (i, option : select.options)
			{
				if (q.len > 0 && !contains_fold(option, q)) continue;
				matches++;
				@node(
					(SelectOption) {
						.text = option,
						.style = self.style,
						.width = self.width,
						.index = (usz)i,
						.chosen = (usz)i == select.selected,
						.host = self.host,
					}
				)
					.with_id(option);
			}
			if (matches == 0)
			{
				@node((SelectEmpty) { .style = self.style, .width = self.width });
			}
		};
	};
}

fn void SelectOptions.update(&self, Element* elem, float dt) @dynamic
{
	Select* select = self.host.widget_as(Select);
	bool same      = self.built && (String)self.shown_query[:self.shown_len] == select.query();
	if (!same) elem.request_build();
}

<*
 The row that stands in for an empty result: a searchable Select whose filter
 matches nothing shows this rather than a blank panel. Internal and inert.
*>
struct SelectEmpty (Widget)
{
	MenuStyle style;
	float width;
}

fn Vec2 SelectEmpty.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	return constraints.constrain({ self.width, self.style.item_height });
}

fn void SelectEmpty.paint(&self, Element* elem, Painter* painter) @dynamic
{
	MenuStyle s = self.style;
	Vec2 text   = elem.ui.text.measure(s.font, "No matches", s.text_size);
	painter.text(
		{ CHECK_GUTTER, (elem.size.y - text.y) * 0.5f },
		"No matches",
		{ .font = s.font, .size = s.text_size, .color = s.dim_color }
	);
}

// ASCII case fold — enough for the option labels a Select filters, which are
// names, not prose.
fn char ascii_lower(char c) @local => c >= 'A' && c <= 'Z' ? c + 32 : c;

<*
 Whether `needle` appears in `haystack`, case-insensitively. A plain scan: the
 lists a Select filters are short, so nothing cleverer earns its keep.
*>
fn bool contains_fold(String haystack, String needle)
{
	if (needle.len == 0) return true;
	if (needle.len > haystack.len) return false;
	for (usz i = 0; i + needle.len <= haystack.len; i++)
	{
		bool hit = true;
		for (usz j = 0; j < needle.len; j++)
		{
			if (ascii_lower(haystack[i + j]) != ascii_lower(needle[j]))
			{
				hit = false;
				break;
			}
		}
		if (hit) return true;
	}
	return false;
}