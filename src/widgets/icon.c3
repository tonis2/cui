<*
 SVG icons as widgets: `Icon` draws one, `@icon_button` is the usual
 tooltip-button-icon stack.

 ```c3
 const String SAVE = $embed("icons/save.svg");
 widgets::@icon_button(SAVE, "Save the file", (Button) { .size = { 24, 24 }, .on_click = &save });
 ```
*>
module cui::widgets;
import cui;
import std::math;

<*
 One SVG icon, centred in the space it takes.
*>
struct Icon (Widget)
{
	String svg; // borrowed; a $embed or a literal
	float size; // the viewBox's long side, in pixels
	Color color;
	Vec2 box; // per axis: 0 = the space offered (or `size` when that is unbounded)
}

fn Vec2 Icon.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	Vec2 want = self.box;
	if (want.x == 0) want.x = constraints.max.x < cui::UNBOUNDED ? constraints.max.x : self.size;
	if (want.y == 0) want.y = constraints.max.y < cui::UNBOUNDED ? constraints.max.y : self.size;
	return constraints.constrain(want);
}

fn void Icon.paint(&self, Element* elem, Painter* painter) @dynamic
{
	painter.icon(elem.size * 0.5f, self.size, self.svg, self.color);
}

<*
 A button showing an icon, with a tooltip. Use inside a `@tree` body.

 @param svg : "The icon"
 @param text : "The tooltip"
 @param button : "The button: size, styles and on_click"
 @param ink : "The icon's colour"
 @return "The button element, for with_id"
*>
macro Element* @icon_button(String svg, String text, Button button, Color ink, float size = 16, String hint = "")
{
	Element* made;
	@tree(tip(text, hint))
	{
		made = @tree(button)
		{
			@node((Icon) { .svg = svg, .size = size, .color = ink });
		};
	};
	return made;
}

// ---------------------------------------------------------------------------

<*
 Visual style for `IconButton`. Follows the `IconStripStyle` convention: a
 zero `size.x` means "use DEFAULT_ICON_BUTTON_STYLE wholesale".
*>
struct IconButtonStyle
{
	Color fill; // resting background; alpha 0 = transparent
	Color hover; // background while hovered
	Color press; // background while held
	Color active; // background while active
	Color danger_hover; // background while danger and hovered
	Color danger_press; // background while danger and held
	Color ink; // resting icon colour
	Color hover_ink; // icon colour while hovered; alpha 0 = ink
	Color active_ink; // icon colour while active
	Color danger_ink; // icon colour while danger
	Color dim_ink; // icon colour while dimmed or disabled
	Color border; // resting border colour
	Color active_border; // border colour while active; alpha 0 = border
	float border_width;
	Vec4 border_radius;
	Vec2 size; // default button box; 0 = the whole style defaults
	float icon_size; // default icon viewBox long side in px
}

const IconButtonStyle DEFAULT_ICON_BUTTON_STYLE = {
	.fill = { 0.0, 0.0, 0.0, 0.0 },
	.hover = { 0.28, 0.31, 0.40, 1.0 },
	.press = { 0.22, 0.25, 0.33, 1.0 },
	.active = { 0.95, 0.60, 0.20, 1.0 },
	.danger_hover = { 0.38, 0.16, 0.18, 1.0 },
	.danger_press = { 0.30, 0.12, 0.14, 1.0 },
	.ink = { 0.92, 0.93, 0.95, 1.0 },
	.hover_ink = { 0.96, 0.97, 0.99, 1.0 },
	.active_ink = { 0.05, 0.06, 0.09, 1.0 },
	.danger_ink = { 0.95, 0.42, 0.42, 1.0 },
	.dim_ink = { 0.45, 0.48, 0.55, 1.0 },
	.border_radius = { 6.0, 6.0, 6.0, 6.0 },
	.size = { 28.0, 28.0 },
	.icon_size = 16.0,
};

<*
 Returns this style if `size.x > 0`, otherwise `DEFAULT_ICON_BUTTON_STYLE`.
*>
fn IconButtonStyle IconButtonStyle.resolved(self)
{
	return self.size.x > 0 ? self : DEFAULT_ICON_BUTTON_STYLE;
}

<*
 Returns this style when `size.x > 0`, otherwise the watched `Theme` style or
 `DEFAULT_ICON_BUTTON_STYLE`.

 @param elem : `The element querying the style.`
*>
fn IconButtonStyle IconButtonStyle.resolved_for(self, Element* elem)
{
	if (self.size.x > 0) return self;
	if (try theme = theme_of(elem)) return theme.icon_button_style();
	return DEFAULT_ICON_BUTTON_STYLE;
}

<*
 Standalone clickable SVG icon button for tool rails and single icon actions.

 Sizes to `style.size` (or `size` per axis) instead of expanding to fill, so
 it drops straight into a vertical `Column` rail or horizontal `Row`. Supports
 `active`, `danger`, `dimmed` (still clickable) and `disabled` (non-interactive,
 consumes left clicks without firing callbacks) states, plus `on_click` /
 `on_press`.
*>
struct IconButton (Widget)
{
	String svg; // borrowed; $embed or literal
	bool active;
	bool danger;
	bool dimmed;
	bool disabled;
	IconButtonStyle style;
	Vec2 size; // per axis: 0 = style.size
	float icon_size; // 0 = style.icon_size
	OnClick on_click; // optional; called on click-release inside
	OnPress on_press; // optional; the same, handed this button's element
	bool hovered;
	bool held;
}

<*
 Sizes to `size` per axis, falling back to `style.size`, clamped to the
 constraints.

 @param elem : `The element this widget is attached to.`
 @param constraints : `The size range offered by the parent.`
 @return `The resolved button size.`
*>
fn Vec2 IconButton.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	IconButtonStyle s = self.style.resolved_for(elem);
	return constraints.constrain(
		{
			self.size.x > 0 ? self.size.x : s.size.x,
			self.size.y > 0 ? self.size.y : s.size.y,
		}
	);
}

<*
 Draws the background/border rect when visible for the current state, then the
 centred SVG icon.

 @param elem : `The element this widget is attached to.`
 @param painter : `The painter to draw into, in element-local coordinates.`
*>
fn void IconButton.paint(&self, Element* elem, Painter* painter) @dynamic
{
	IconButtonStyle s = self.style.resolved_for(elem);
	Color bg          = s.fill;
	Color ink         = s.ink;
	Color border      = s.border;

	if (self.disabled)
	{
		ink = s.dim_ink;
	}
	else if (self.active)
	{
		bg = self.held ? s.active.dim(0.85f) : s.active;
		ink = s.active_ink;
		if (((Vec4)s.active_border).w > 0) border = s.active_border;
	}
	else if (self.danger)
	{
		if (self.held && ((Vec4)s.danger_press).w > 0)
		{
			bg = s.danger_press;
		}
		else if (self.hovered && ((Vec4)s.danger_hover).w > 0)
		{
			bg = s.danger_hover;
		}
		ink = self.dimmed ? s.dim_ink : s.danger_ink;
	}
	else
	{
		if (self.held && ((Vec4)s.press).w > 0)
		{
			bg = s.press;
		}
		else if (self.hovered && ((Vec4)s.hover).w > 0)
		{
			bg = s.hover;
		}
		if (self.dimmed)
		{
			ink = s.dim_ink;
		}
		else if (self.hovered && ((Vec4)s.hover_ink).w > 0)
		{
			ink = s.hover_ink;
		}
	}

	if (((Vec4)bg).w > 0 || s.border_width > 0)
	{
		painter.rect(
			{ 0, 0 },
			elem.size,
			{
				.color = bg,
				.border_color = border,
				.border_width = s.border_width,
				.border_radius = s.border_radius,
			}
		);
	}
	if (self.svg.len > 0)
	{
		painter.icon(elem.size * 0.5f, self.icon_size > 0 ? self.icon_size : s.icon_size, self.svg, ink);
	}
	paint_focus_ring(elem, painter, s.border_radius);
}

fn void IconButton.mount(&self, Element* elem) @dynamic
{
	elem.focusable = true;
}

fn bool IconButton.on_key(&self, Element* elem, KeyEvent event) @dynamic
{
	if (self.disabled || !event.down) return false;
	if (event.key != Key.RETURN && event.key != Key.KP_RETURN && event.key != Key.SPACE) return false;
	if (self.on_click) self.on_click(elem.ui);
	if (self.on_press) self.on_press(elem);
	return true;
}

<*
 Tracks hover state, sets the cursor (default when disabled), and repaints.

 @param elem : `The element this widget is attached to.`
 @param entered : `True when the pointer entered, false when it left.`
*>
fn void IconButton.on_hover(&self, Element* elem, bool entered) @dynamic
{
	self.hovered = entered;
	if (entered) elem.set_cursor(self.disabled ? Cursor.DEFAULT : Cursor.POINTING_HAND);
	elem.request_paint();
}

<*
 Tracks held state and fires `on_click` / `on_press` when a left press is
 released inside. When disabled, left presses and releases are consumed without
 firing callbacks.

 @param elem : `The element this widget is attached to.`
 @param event : `The mouse event.`
 @return `True when the event was consumed.`
*>
fn bool IconButton.on_mouse(&self, Element* elem, MouseEvent event) @dynamic
{
	if (self.disabled)
	{
		if (event.button != MouseButton.LEFT) return false;
		if (event.kind == MouseEventKind.RELEASE) self.held = false;
		return event.kind == MouseEventKind.PRESS || event.kind == MouseEventKind.RELEASE;
	}
	switch (event.kind)
	{
		case PRESS:
			if (event.button != MouseButton.LEFT) return false;
			self.held = true;
			elem.request_paint();
			return true;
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
