<*
 Press-any-key capture button for game controls and desktop shortcut settings.

 Clicking (or pressing Enter/Space while focused) enters listening mode and
 captures the next key press, optionally with held modifiers when `chord` is
 true. Escape cancels listening without changing the binding; Backspace/Delete
 clears it when `clearable` is true.
*>
module cui::widgets;
import cui;
import std::math;

<*
 Callback invoked when a `KeybindButton` captures or clears a binding.
*>
alias OnKeybind = fn void(Ui* ui, Key key, Modifiers mods);
alias OnKeybindElem = fn void(Element* elem, Key key, Modifiers mods);

<*
 Visual style for `KeybindButton`. A zero `height` selects the active `Theme`
 or `DEFAULT_KEYBIND_BUTTON_STYLE` wholesale.
*>
struct KeybindButtonStyle
{
	Color background;
	Color hover;
	Color listening_bg;
	Color border;
	Color listening_border;
	Color text;
	Color listening_text;
	Color empty_text;
	Vec4 border_radius;
	float border_width;
	FontId font;
	float text_size;
	float height; // 0 = resolve from Theme or DEFAULT_KEYBIND_BUTTON_STYLE
	float pad_x;
	float min_width;
}

const KeybindButtonStyle DEFAULT_KEYBIND_BUTTON_STYLE = {
	.background = { 0.20, 0.22, 0.28, 1.0 },
	.hover = { 0.28, 0.31, 0.40, 1.0 },
	.listening_bg = { 0.26, 0.22, 0.14, 1.0 },
	.border = { 0.28, 0.30, 0.38, 1.0 },
	.listening_border = { 0.95, 0.60, 0.20, 1.0 },
	.text = { 0.92, 0.93, 0.95, 1.0 },
	.listening_text = { 0.95, 0.60, 0.20, 1.0 },
	.empty_text = { 0.55, 0.58, 0.66, 1.0 },
	.border_radius = { 4.0, 4.0, 4.0, 4.0 },
	.border_width = 1.0,
	.text_size = 13.0,
	.height = 26.0,
	.pad_x = 12.0,
	.min_width = 96.0,
};

<*
 Returns this style when `height > 0`, otherwise `DEFAULT_KEYBIND_BUTTON_STYLE`.
*>
fn KeybindButtonStyle KeybindButtonStyle.resolved(self)
{
	return self.height > 0.0f ? self : DEFAULT_KEYBIND_BUTTON_STYLE;
}

<*
 Returns this style when `height > 0`, otherwise the watched `Theme` style or
 `DEFAULT_KEYBIND_BUTTON_STYLE`.

 @param elem : `The element querying the style.`
*>
fn KeybindButtonStyle KeybindButtonStyle.resolved_for(self, Element* elem)
{
	if (self.height > 0.0f) return self;
	if (try theme = theme_of(elem)) return theme.keybind_button_style();
	return DEFAULT_KEYBIND_BUTTON_STYLE;
}

<*
 Button that enters listening mode on click and captures a key or chord.
*>
struct KeybindButton (Widget)
{
	Key key;
	Modifiers mods;
	bool chord; // capture Shift/Ctrl/Alt/Super alongside a non-modifier key
	bool clearable; // Backspace/Delete while listening unbinds the key
	String placeholder; // shown when unbound; empty uses "Unbound"
	String prompt; // shown while listening; empty uses "Press a key..."
	bool disabled;
	Vec2 size; // per axis: 0 = auto size from text and style
	KeybindButtonStyle style;
	OnKeybind on_change;
	OnKeybindElem on_change_elem;

	bool listening;
	bool hovered;
	bool held;
}

fn String KeybindButton.display_text(&self, char[] buf)
{
	if (self.listening)
	{
		return self.prompt.len > 0 ? self.prompt : "Press a key...";
	}
	String empty_label = self.placeholder.len > 0 ? self.placeholder : "Unbound";
	return cui::format_chord(self.key, self.mods, buf, empty_label);
}

fn void KeybindButton.mount(&self, Element* elem) @dynamic
{
	elem.focusable = true;
}

<*
 Sizes width to fit the displayed binding (at least `style.min_width`) and
 height to `style.height` when zero.

 @param elem : `The element this widget is attached to.`
 @param constraints : `The size range offered by the parent.`
 @return `The resolved button size.`
*>
fn Vec2 KeybindButton.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	KeybindButtonStyle s = self.style.resolved_for(elem);
	char[64] buf;
	String text = self.display_text(buf[..]);
	float text_w = elem.ui.text.measure(s.font, text, s.text_size).x;
	float w = self.size.x > 0.0f ? self.size.x : math::max(text_w + s.pad_x * 2.0f, s.min_width);
	float h = self.size.y > 0.0f ? self.size.y : s.height;
	return constraints.constrain({ w, h });
}

<*
 Paints the button surface, border, centered binding text, and focus ring.

 @param elem : `The element this widget is attached to.`
 @param painter : `The painter collecting this element's drawings.`
*>
fn void KeybindButton.paint(&self, Element* elem, Painter* painter) @dynamic
{
	KeybindButtonStyle s = self.style.resolved_for(elem);
	if (elem.size.x <= 0.0f || elem.size.y <= 0.0f) return;

	Color bg = s.background;
	Color border = s.border;
	if (self.listening)
	{
		bg = s.listening_bg;
		border = s.listening_border;
	}
	else if (self.hovered && !self.disabled)
	{
		bg = s.hover;
	}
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
	paint_focus_ring(elem, painter, s.border_radius);

	char[64] buf;
	String text = self.display_text(buf[..]);
	Color ink = s.text;
	if (self.listening)
	{
		ink = s.listening_text;
	}
	else if (self.key == Key.EMPTY)
	{
		ink = s.empty_text;
	}
	Vec2 measured = elem.ui.text.measure(s.font, text, s.text_size);
	painter.text(
		(elem.size - measured) * 0.5f,
		text,
		{ .font = s.font, .size = s.text_size, .color = ink }
	);
}

<*
 Updates hover highlight and pointer cursor.

 @param elem : `The element this widget is attached to.`
 @param entered : `True on enter, false on leave.`
*>
fn void KeybindButton.on_hover(&self, Element* elem, bool entered) @dynamic
{
	self.hovered = entered;
	if (!self.disabled && entered)
	{
		elem.set_cursor(Cursor.POINTING_HAND);
	}
	else if (!entered)
	{
		elem.set_cursor(Cursor.DEFAULT);
	}
	elem.request_paint();
}

<*
 Enters listening mode on left-click release inside the button.

 @param elem : `The element this widget is attached to.`
 @param event : `The mouse event.`
 @return `True when the event was consumed.`
*>
fn bool KeybindButton.on_mouse(&self, Element* elem, MouseEvent event) @dynamic
{
	if (self.disabled) return event.kind == MouseEventKind.PRESS || event.kind == MouseEventKind.RELEASE;
	switch (event.kind)
	{
		case PRESS:
			if (event.button != MouseButton.LEFT) return false;
			self.held = true;
			return true;
		case RELEASE:
			if (event.button != MouseButton.LEFT || !self.held) return false;
			self.held = false;
			if (elem.contains_local(event.pos))
			{
				self.listening = true;
				elem.request_focus();
				elem.request_layout();
				elem.request_paint();
			}
			return true;
		default:
			return false;
	}
}

<*
 Captures the next key press while listening, blocking Tab traversal and shortcuts.

 @param elem : `The element this widget is attached to.`
 @param event : `The key edge event.`
 @return `True when the event was consumed.`
*>
fn bool KeybindButton.on_key(&self, Element* elem, KeyEvent event) @dynamic
{
	if (self.disabled) return false;
	if (!self.listening)
	{
		if (event.down && (event.key == Key.RETURN || event.key == Key.KP_RETURN || event.key == Key.SPACE))
		{
			self.listening = true;
			elem.request_layout();
			elem.request_paint();
			return true;
		}
		return false;
	}

	// Consume every key while listening so Tab traversal and global shortcuts cannot hijack capture.
	if (!event.down) return true;

	if (event.key == Key.ESCAPE)
	{
		self.listening = false;
		elem.request_layout();
		elem.request_paint();
		return true;
	}
	if (self.clearable && (event.key == Key.BACKSPACE || event.key == Key.DELETE))
	{
		bool changed = self.key != Key.EMPTY || !self.mods.none();
		self.key = Key.EMPTY;
		self.mods = { };
		self.listening = false;
		elem.request_layout();
		elem.request_paint();
		if (changed && self.on_change) self.on_change(elem.ui, self.key, self.mods);
		if (changed && self.on_change_elem) self.on_change_elem(elem, self.key, self.mods);
		return true;
	}
	if (self.chord && cui::is_modifier_key(event.key))
	{
		return true;
	}

	Modifiers next_mods = self.chord ? elem.ui.input.modifiers() : (Modifiers){ };
	bool changed = self.key != event.key || !self.mods.equals(next_mods);
	self.key = event.key;
	self.mods = next_mods;
	self.listening = false;
	elem.request_layout();
	elem.request_paint();
	if (changed && self.on_change) self.on_change(elem.ui, self.key, self.mods);
	if (changed && self.on_change_elem) self.on_change_elem(elem, self.key, self.mods);
	return true;
}

<*
 Exits listening mode if focus moves away.

 @param elem : `The element this widget is attached to.`
 @param dt : `Seconds elapsed since the previous frame.`
*>
fn void KeybindButton.update(&self, Element* elem, float dt) @dynamic
{
	if (self.listening && elem.ui.focused != elem)
	{
		self.listening = false;
		elem.request_layout();
		elem.request_paint();
	}
}
