<*
 HSVA color picker with a saturation/value square, 6-segment hue bar, optional
 alpha bar over a checkerboard, preview swatch, and editable hex input.
*>
module cui::widgets;
import cui;
import std::io;
import std::math;

<*
 Excuse raised by `parse_hex_color` when the input is not a valid hex color.
*>
excuse INVALID_COLOR;

<*
 Callback invoked when a `ColorPicker` color changes or commits.
*>
alias OnColor = fn void(Ui* ui, Color color);
alias OnColorElem = fn void(Element* elem, Color color);

fn int hex_digit(char c) @local
{
	if (c >= '0' && c <= '9') return c - '0';
	if (c >= 'a' && c <= 'f') return c - 'a' + 10;
	if (c >= 'A' && c <= 'F') return c - 'A' + 10;
	return -1;
}

<*
 Converts linear/sRGB RGBA channels in [0, 1] to HSV `{ h [0, 360), s [0, 1], v [0, 1] }`.

 @param c : `Input color.`
 @return `HSV components as Vec3.`
*>
fn Vec3 rgb_to_hsv(Color c)
{
	Vec4 rgba = (Vec4)c;
	float r = math::clamp(rgba.x, 0.0f, 1.0f);
	float g = math::clamp(rgba.y, 0.0f, 1.0f);
	float b = math::clamp(rgba.z, 0.0f, 1.0f);

	float hi = math::max(r, math::max(g, b));
	float lo = math::min(r, math::min(g, b));
	float delta = hi - lo;

	float h = 0.0f;
	if (delta > 1e-6f)
	{
		if (hi == r)
		{
			h = 60.0f * ((g - b) / delta);
		}
		else if (hi == g)
		{
			h = 60.0f * ((b - r) / delta + 2.0f);
		}
		else
		{
			h = 60.0f * ((r - g) / delta + 4.0f);
		}
		if (h < 0.0f) h += 360.0f;
		if (h >= 360.0f) h -= 360.0f;
	}
	float s = hi > 1e-6f ? delta / hi : 0.0f;
	return { h, s, hi };
}

<*
 Converts HSV (`h` degrees, `s` and `v` in [0, 1]) and alpha to `Color`.

 @param h : `Hue angle in degrees.`
 @param s : `Saturation in [0, 1].`
 @param v : `Value/brightness in [0, 1].`
 @param a : `Alpha in [0, 1].`
 @return `Converted RGBA color.`
*>
fn Color hsv_to_rgb(float h, float s, float v, float a = 1.0f)
{
	float hue = h - math::floor(h / 360.0f) * 360.0f;
	float sat = math::clamp(s, 0.0f, 1.0f);
	float val = math::clamp(v, 0.0f, 1.0f);
	float alpha = math::clamp(a, 0.0f, 1.0f);

	float c = val * sat;
	float sector = hue / 60.0f;
	float mod2 = sector - math::floor(sector / 2.0f) * 2.0f;
	float x = c * (1.0f - math::abs(mod2 - 1.0f));
	float m = val - c;

	float r = 0.0f;
	float g = 0.0f;
	float b = 0.0f;
	switch ((int)sector)
	{
		case 0: r = c; g = x; b = 0.0f;
		case 1: r = x; g = c; b = 0.0f;
		case 2: r = 0.0f; g = c; b = x;
		case 3: r = 0.0f; g = x; b = c;
		case 4: r = x; g = 0.0f; b = c;
		default: r = c; g = 0.0f; b = x;
	}
	return { r + m, g + m, b + m, alpha };
}

<*
 Parses a `#RGB`, `#RGBA`, `#RRGGBB`, or `#RRGGBBAA` hex string (leading `#` optional).

 @param hex : `Hex color string.`
 @return `Parsed RGBA color in [0, 1].`
 @return? INVALID_COLOR : `Empty string, wrong digit count, or non-hex character.`
*>
fn Color? parse_hex_color(String hex)
{
	String s = hex.trim();
	if (s.len > 0 && s[0] == '#') s = s[1..];
	if (s.len != 3 && s.len != 4 && s.len != 6 && s.len != 8) return INVALID_COLOR~;

	int[8] d;
	for (usz i = 0; i < s.len; i++)
	{
		int v = hex_digit(s[i]);
		if (v < 0) return INVALID_COLOR~;
		d[i] = v;
	}

	if (s.len == 3 || s.len == 4)
	{
		float r = (float)(d[0] * 17) / 255.0f;
		float g = (float)(d[1] * 17) / 255.0f;
		float b = (float)(d[2] * 17) / 255.0f;
		float a = s.len == 4 ? (float)(d[3] * 17) / 255.0f : 1.0f;
		return { r, g, b, a };
	}

	float r = (float)(d[0] * 16 + d[1]) / 255.0f;
	float g = (float)(d[2] * 16 + d[3]) / 255.0f;
	float b = (float)(d[4] * 16 + d[5]) / 255.0f;
	float a = s.len == 8 ? (float)(d[6] * 16 + d[7]) / 255.0f : 1.0f;
	return { r, g, b, a };
}

<*
 Formats a `Color` as uppercase `#RRGGBBAA` (or `#RRGGBB`) into `buf`.

 @param c : `Color to format.`
 @param buf : `Destination buffer (at least 9 bytes for alpha).`
 @param include_alpha : `True for #RRGGBBAA, false for #RRGGBB.`
 @return `Slice of buf containing the formatted string.`
*>
fn String format_hex_color(Color c, char[] buf, bool include_alpha = true)
{
	Vec4 rgba = (Vec4)c;
	int r = (int)(math::clamp(rgba.x, 0.0f, 1.0f) * 255.0f + 0.5f);
	int g = (int)(math::clamp(rgba.y, 0.0f, 1.0f) * 255.0f + 0.5f);
	int b = (int)(math::clamp(rgba.z, 0.0f, 1.0f) * 255.0f + 0.5f);
	if (include_alpha)
	{
		int a = (int)(math::clamp(rgba.w, 0.0f, 1.0f) * 255.0f + 0.5f);
		return (String)(io::bprintf(buf, "#%02X%02X%02X%02X", r, g, b, a) ?? "");
	}
	return (String)(io::bprintf(buf, "#%02X%02X%02X", r, g, b) ?? "");
}

<*
 Visual style for `ColorPicker`. A zero `sv_height` selects the active `Theme`
 or `DEFAULT_COLOR_PICKER_STYLE` wholesale.
*>
struct ColorPickerStyle
{
	Color background;
	Color border;
	Color border_focused;
	Color input_bg;
	Color text;
	Color selection;
	Color caret;
	Color checker_a;
	Color checker_b;
	FontId font;
	float text_size;
	float sv_height; // 0 = resolve from Theme or DEFAULT_COLOR_PICKER_STYLE
	float bar_height;
	float input_height;
	float gap;
	float pad;
	float width;
	Vec4 border_radius;
	float border_width;
}

const ColorPickerStyle DEFAULT_COLOR_PICKER_STYLE = {
	.background = { 0.16, 0.17, 0.22, 1.0 },
	.border = { 0.28, 0.30, 0.38, 1.0 },
	.border_focused = { 0.95, 0.60, 0.20, 1.0 },
	.input_bg = { 0.13, 0.14, 0.18, 1.0 },
	.text = { 0.92, 0.93, 0.95, 1.0 },
	.selection = { 0.95, 0.60, 0.20, 0.35 },
	.caret = { 0.92, 0.93, 0.95, 1.0 },
	.checker_a = { 0.30, 0.32, 0.36, 1.0 },
	.checker_b = { 0.45, 0.47, 0.52, 1.0 },
	.text_size = 13.0,
	.sv_height = 140.0,
	.bar_height = 16.0,
	.input_height = 24.0,
	.gap = 8.0,
	.pad = 10.0,
	.width = 220.0,
	.border_radius = { 6.0, 6.0, 6.0, 6.0 },
	.border_width = 1.0,
};

<*
 Returns this style when `sv_height > 0`, otherwise `DEFAULT_COLOR_PICKER_STYLE`.
*>
fn ColorPickerStyle ColorPickerStyle.resolved(self)
{
	return self.sv_height > 0.0f ? self : DEFAULT_COLOR_PICKER_STYLE;
}

<*
 Returns this style when `sv_height > 0`, otherwise the watched `Theme` style
 or `DEFAULT_COLOR_PICKER_STYLE`.

 @param elem : `The element querying the style.`
*>
fn ColorPickerStyle ColorPickerStyle.resolved_for(self, Element* elem)
{
	if (self.sv_height > 0.0f) return self;
	if (try theme = theme_of(elem)) return theme.color_picker_style();
	return DEFAULT_COLOR_PICKER_STYLE;
}

enum ColorDragPart : char @local
{
	NONE,
	SV,
	HUE,
	ALPHA,
}

struct PickerRect @local
{
	Vec2 pos;
	Vec2 size;
}

fn bool PickerRect.contains(self, Vec2 p)
{
	return p.x >= self.pos.x && p.y >= self.pos.y
		&& p.x < self.pos.x + self.size.x && p.y < self.pos.y + self.size.y;
}

struct PickerLayout @local
{
	PickerRect sv;
	PickerRect hue;
	PickerRect alpha;
	PickerRect swatch;
	PickerRect hex;
}

fn bool color_equal(Color a, Color b) @local
{
	Vec4 va = (Vec4)a;
	Vec4 vb = (Vec4)b;
	return math::abs(va.x - vb.x) <= 1e-5f
		&& math::abs(va.y - vb.y) <= 1e-5f
		&& math::abs(va.z - vb.z) <= 1e-5f
		&& math::abs(va.w - vb.w) <= 1e-5f;
}

fn bool is_hex_char(char c) @local
{
	return hex_digit(c) >= 0 || c == '#';
}

fn void paint_checkerboard(Painter* painter, Vec2 pos, Vec2 size, float tile, Color a, Color b) @local
{
	if (size.x <= 0.0f || size.y <= 0.0f || tile <= 0.0f) return;
	for (float y = 0.0f; y < size.y; y += tile)
	{
		int row = (int)(y / tile);
		float h = math::min(tile, size.y - y);
		for (float x = 0.0f; x < size.x; x += tile)
		{
			int col = (int)(x / tile);
			float w = math::min(tile, size.x - x);
			painter.rect(pos + (Vec2){ x, y }, { w, h }, { .color = ((row + col) & 1) == 0 ? a : b });
		}
	}
}

<*
 Interactive HSVA color picker with hex editing.
*>
struct ColorPicker (Widget)
{
	Color value;
	bool hide_alpha;
	bool disabled;
	Vec2 size; // per axis: 0 = default picker dimensions
	ColorPickerStyle style;
	OnColor on_change;
	OnColor on_commit;
	OnColorElem on_change_elem;
	OnColorElem on_commit_elem;

	float hue;
	float sat;
	float val;
	float alpha;
	Color synced_value;
	bool synced;
	ColorDragPart dragging;
	Color drag_start_color;
	bool editing;
	char[16] edit_buf;
	usz edit_len;
	usz caret;
	usz anchor;
}

fn void ColorPicker.sync_hsv(&self)
{
	if (self.synced && color_equal(self.value, self.synced_value)) return;
	Vec3 hsv = rgb_to_hsv(self.value);
	if (hsv.y > 1e-5f) self.hue = hsv.x;
	self.sat = hsv.y;
	self.val = hsv.z;
	self.alpha = self.hide_alpha ? 1.0f : math::clamp(((Vec4)self.value).w, 0.0f, 1.0f);
	self.synced_value = self.value;
	self.synced = true;
}

fn void ColorPicker.fire_change(&self, Element* elem)
{
	if (self.on_change) self.on_change(elem.ui, self.value);
	if (self.on_change_elem) self.on_change_elem(elem, self.value);
}

fn void ColorPicker.fire_commit(&self, Element* elem)
{
	if (self.on_commit) self.on_commit(elem.ui, self.value);
	if (self.on_commit_elem) self.on_commit_elem(elem, self.value);
}

fn void ColorPicker.apply_hsv(&self, Element* elem, bool fire_change)
{
	if (self.hide_alpha) self.alpha = 1.0f;
	Color next = hsv_to_rgb(self.hue, self.sat, self.val, self.alpha);
	bool changed = !color_equal(next, self.value);
	self.value = next;
	self.synced_value = next;
	self.synced = true;
	elem.request_paint();
	if (changed && fire_change) self.fire_change(elem);
}

<*
 Sets the picker color programmatically and keeps HSV state synchronized.

 @param elem : `The ColorPicker element.`
 @param color : `New RGBA color.`
*>
fn void ColorPicker.set_color(&self, Element* elem, Color color)
{
	Vec4 rgba = (Vec4)color;
	if (self.hide_alpha) rgba.w = 1.0f;
	self.value = (Color){
		math::clamp(rgba.x, 0.0f, 1.0f),
		math::clamp(rgba.y, 0.0f, 1.0f),
		math::clamp(rgba.z, 0.0f, 1.0f),
		math::clamp(rgba.w, 0.0f, 1.0f),
	};
	self.synced = false;
	self.sync_hsv();
	elem.request_paint();
}

fn PickerLayout ColorPicker.geom(&self, ColorPickerStyle s, Vec2 box)
{
	float inner_w = math::max(box.x - 2.0f * s.pad, 0.0f);
	float y = s.pad;
	float fixed_below = s.bar_height + s.gap + s.input_height + s.gap;
	if (!self.hide_alpha) fixed_below += s.bar_height + s.gap;
	float sv_h = math::max(box.y - 2.0f * s.pad - fixed_below, 24.0f);

	PickerLayout l;
	l.sv = { { s.pad, y }, { inner_w, sv_h } };
	y += sv_h + s.gap;
	l.hue = { { s.pad, y }, { inner_w, s.bar_height } };
	y += s.bar_height + s.gap;
	if (!self.hide_alpha)
	{
		l.alpha = { { s.pad, y }, { inner_w, s.bar_height } };
		y += s.bar_height + s.gap;
	}
	float swatch_w = math::min(s.input_height * 1.4f, inner_w);
	l.swatch = { { s.pad, y }, { swatch_w, s.input_height } };
	float hex_x = s.pad + swatch_w + s.gap;
	l.hex = { { hex_x, y }, { math::max(box.x - s.pad - hex_x, 0.0f), s.input_height } };
	return l;
}

fn void ColorPicker.update_from_point(&self, Element* elem, ColorDragPart part, Vec2 pos)
{
	ColorPickerStyle s = self.style.resolved_for(elem);
	PickerLayout l = self.geom(s, elem.size);
	switch (part)
	{
		case SV:
			if (l.sv.size.x > 0.0f) self.sat = math::clamp((pos.x - l.sv.pos.x) / l.sv.size.x, 0.0f, 1.0f);
			if (l.sv.size.y > 0.0f) self.val = math::clamp(1.0f - (pos.y - l.sv.pos.y) / l.sv.size.y, 0.0f, 1.0f);
			self.apply_hsv(elem, true);
		case HUE:
			if (l.hue.size.x > 0.0f)
			{
				self.hue = math::clamp((pos.x - l.hue.pos.x) / l.hue.size.x, 0.0f, 1.0f) * 360.0f;
				if (self.hue >= 360.0f) self.hue = 359.99f;
			}
			self.apply_hsv(elem, true);
		case ALPHA:
			if (l.alpha.size.x > 0.0f)
			{
				self.alpha = math::clamp((pos.x - l.alpha.pos.x) / l.alpha.size.x, 0.0f, 1.0f);
			}
			self.apply_hsv(elem, true);
		case NONE:
			break;
	}
}

fn void ColorPicker.replace_range(&self, usz start, usz end, String insert)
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
	usz room = self.edit_buf.len - (self.edit_len - removed);
	usz add = math::min((usz)insert.len, room);
	usz tail = self.edit_len - end;
	if (tail > 0) mem::move(&self.edit_buf[start + add], &self.edit_buf[end], (sz)tail);
	if (add > 0) mem::copy(&self.edit_buf[start], insert.ptr, (sz)add);
	self.edit_len = self.edit_len - removed + add;
	self.caret = start + add;
	self.anchor = self.caret;
}

fn void ColorPicker.insert_filtered(&self, String text)
{
	char[16] filtered;
	usz n = 0;
	for (usz i = 0; i < text.len && n < filtered.len; i++)
	{
		if (is_hex_char(text[i])) filtered[n++] = text[i];
	}
	if (n == 0) return;
	self.replace_range(self.anchor, self.caret, (String)filtered[:n]);
}

fn void ColorPicker.enter_edit(&self, Element* elem)
{
	String s = format_hex_color(self.value, self.edit_buf[..], !self.hide_alpha);
	self.edit_len = s.len;
	self.anchor = 0;
	self.caret = self.edit_len;
	self.editing = true;
	elem.request_focus();
	elem.set_cursor(Cursor.IBEAM);
	elem.request_paint();
}

fn void ColorPicker.commit_edit(&self, Element* elem)
{
	Color before = self.value;
	String text = ((String)self.edit_buf[:self.edit_len]).trim();
	if (try parsed = parse_hex_color(text))
	{
		Vec4 rgba = (Vec4)parsed;
		if (self.hide_alpha) rgba.w = 1.0f;
		self.value = (Color)rgba;
		self.synced = false;
		self.sync_hsv();
	}
	self.editing = false;
	elem.set_cursor(Cursor.DEFAULT);
	elem.request_paint();
	if (!color_equal(self.value, before))
	{
		self.fire_change(elem);
		self.fire_commit(elem);
	}
}

fn void ColorPicker.cancel_edit(&self, Element* elem)
{
	self.editing = false;
	elem.set_cursor(Cursor.DEFAULT);
	elem.request_paint();
}

fn void ColorPicker.mount(&self, Element* elem) @dynamic
{
	elem.focusable = true;
}

<*
 Sizes the picker to `self.size` or the style's natural panel dimensions.

 @param elem : `The element this widget is attached to.`
 @param constraints : `The size range offered by the parent.`
 @return `The resolved picker size.`
*>
fn Vec2 ColorPicker.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	ColorPickerStyle s = self.style.resolved_for(elem);
	self.sync_hsv();
	float natural_h = 2.0f * s.pad + s.sv_height + s.bar_height + s.input_height + 2.0f * s.gap;
	if (!self.hide_alpha) natural_h += s.bar_height + s.gap;
	return constraints.constrain(
		{
			self.size.x > 0.0f ? self.size.x : s.width,
			self.size.y > 0.0f ? self.size.y : natural_h,
		}
	);
}

<*
 Paints the panel, SV square, hue bar, optional alpha bar, swatch, and hex field.

 @param elem : `The element this widget is attached to.`
 @param painter : `The painter collecting this element's drawings.`
*>
fn void ColorPicker.paint(&self, Element* elem, Painter* painter) @dynamic
{
	ColorPickerStyle s = self.style.resolved_for(elem);
	if (elem.size.x <= 0.0f || elem.size.y <= 0.0f) return;
	self.sync_hsv();

	painter.rect(
		{ 0.0f, 0.0f },
		elem.size,
		{
			.color = s.background,
			.border_color = s.border,
			.border_width = s.border_width,
			.border_radius = s.border_radius,
		}
	);

	PickerLayout l = self.geom(s, elem.size);

	// SV square: white -> pure hue horizontally, transparent -> black vertically.
	Color pure = hsv_to_rgb(self.hue, 1.0f, 1.0f, 1.0f);
	painter.linear_gradient(l.sv.pos, l.sv.size, cui::WHITE, pure, angle: 0.0f);
	painter.linear_gradient(l.sv.pos, l.sv.size, { 0.0, 0.0, 0.0, 0.0 }, { 0.0, 0.0, 0.0, 1.0 }, angle: (float)math::HALF_PI);
	painter.rect(l.sv.pos, l.sv.size, { .border_color = s.border, .border_width = 1.0f });

	Vec2 sv_dot = { l.sv.pos.x + self.sat * l.sv.size.x, l.sv.pos.y + (1.0f - self.val) * l.sv.size.y };
	painter.circle(sv_dot, 6.0f, { .border_color = { 0.0, 0.0, 0.0, 0.9 }, .border_width = 2.0f });
	painter.circle(sv_dot, 4.5f, { .border_color = cui::WHITE, .border_width = 1.5f });

	// 6-segment hue rainbow bar.
	const Color[7] HUE_STOPS = {
		{ 1.0, 0.0, 0.0, 1.0 },
		{ 1.0, 1.0, 0.0, 1.0 },
		{ 0.0, 1.0, 0.0, 1.0 },
		{ 0.0, 1.0, 1.0, 1.0 },
		{ 0.0, 0.0, 1.0, 1.0 },
		{ 1.0, 0.0, 1.0, 1.0 },
		{ 1.0, 0.0, 0.0, 1.0 },
	};
	float seg_w = l.hue.size.x / 6.0f;
	for (sz i = 0; i < 6; i++)
	{
		float sx = l.hue.pos.x + (float)i * seg_w;
		float sw = (i == 5) ? (l.hue.pos.x + l.hue.size.x - sx) : seg_w;
		painter.linear_gradient({ sx, l.hue.pos.y }, { sw, l.hue.size.y }, HUE_STOPS[i], HUE_STOPS[i + 1], angle: 0.0f);
	}
	painter.rect(l.hue.pos, l.hue.size, { .border_color = s.border, .border_width = 1.0f });
	float hx = l.hue.pos.x + (self.hue / 360.0f) * l.hue.size.x;
	painter.rect({ hx - 2.0f, l.hue.pos.y - 1.0f }, { 4.0f, l.hue.size.y + 2.0f }, { .border_color = cui::WHITE, .border_width = 1.5f });

	// Optional alpha bar over checkerboard.
	if (!self.hide_alpha)
	{
		float tile = math::max(l.alpha.size.y * 0.5f, 4.0f);
		paint_checkerboard(painter, l.alpha.pos, l.alpha.size, tile, s.checker_a, s.checker_b);
		Vec4 rgb = (Vec4)self.value;
		painter.linear_gradient(
			l.alpha.pos,
			l.alpha.size,
			{ rgb.x, rgb.y, rgb.z, 0.0f },
			{ rgb.x, rgb.y, rgb.z, 1.0f },
			angle: 0.0f
		);
		painter.rect(l.alpha.pos, l.alpha.size, { .border_color = s.border, .border_width = 1.0f });
		float ax = l.alpha.pos.x + self.alpha * l.alpha.size.x;
		painter.rect({ ax - 2.0f, l.alpha.pos.y - 1.0f }, { 4.0f, l.alpha.size.y + 2.0f }, { .border_color = cui::WHITE, .border_width = 1.5f });
	}

	// Preview swatch and hex box.
	paint_checkerboard(painter, l.swatch.pos, l.swatch.size, 6.0f, s.checker_a, s.checker_b);
	painter.rect(l.swatch.pos, l.swatch.size, { .color = self.value, .border_color = s.border, .border_width = 1.0f, .border_radius = { 3, 3, 3, 3 } });

	painter.rect(
		l.hex.pos,
		l.hex.size,
		{
			.color = s.input_bg,
			.border_color = self.editing ? s.border_focused : s.border,
			.border_width = 1.0f,
			.border_radius = { 3, 3, 3, 3 },
		}
	);
	float pad_x = 6.0f;
	if (self.editing)
	{
		String shown = (String)self.edit_buf[:self.edit_len];
		Vec2 line = elem.ui.text.measure(s.font, shown.len > 0 ? shown : "#", s.text_size);
		float ty = l.hex.pos.y + (l.hex.size.y - line.y) * 0.5f;
		if (self.anchor != self.caret)
		{
			usz lo = math::min(self.anchor, self.caret);
			usz hi = math::max(self.anchor, self.caret);
			float x0 = l.hex.pos.x + pad_x + elem.ui.text.measure(s.font, shown[:lo], s.text_size).x;
			float x1 = l.hex.pos.x + pad_x + elem.ui.text.measure(s.font, shown[:hi], s.text_size).x;
			painter.rect({ x0, ty }, { math::max(x1 - x0, 1.0f), line.y }, { .color = s.selection });
		}
		if (shown.len > 0)
		{
			painter.text({ l.hex.pos.x + pad_x, ty }, shown, { .font = s.font, .size = s.text_size, .color = s.text });
		}
		float cx = l.hex.pos.x + pad_x + elem.ui.text.measure(s.font, shown[:self.caret], s.text_size).x;
		painter.rect({ cx, ty }, { 1.0f, line.y }, { .color = s.caret });
	}
	else
	{
		char[16] buf;
		String shown = format_hex_color(self.value, buf[..], !self.hide_alpha);
		Vec2 line = elem.ui.text.measure(s.font, shown, s.text_size);
		painter.text(
			{ l.hex.pos.x + pad_x, l.hex.pos.y + (l.hex.size.y - line.y) * 0.5f },
			shown,
			{ .font = s.font, .size = s.text_size, .color = s.text }
		);
		paint_focus_ring(elem, painter, s.border_radius);
	}
}

<*
 Handles SV/Hue/Alpha drags and click-to-edit on the hex input box.

 @param elem : `The element this widget is attached to.`
 @param event : `The mouse event.`
 @return `True when the event was consumed.`
*>
fn bool ColorPicker.on_mouse(&self, Element* elem, MouseEvent event) @dynamic
{
	if (self.disabled) return event.kind == MouseEventKind.PRESS || event.kind == MouseEventKind.RELEASE;
	ColorPickerStyle s = self.style.resolved_for(elem);
	PickerLayout l = self.geom(s, elem.size);

	switch (event.kind)
	{
		case PRESS:
			if (event.button != MouseButton.LEFT) return false;
			if (l.hex.contains(event.pos))
			{
				if (!self.editing) self.enter_edit(elem);
				return true;
			}
			if (self.editing) self.commit_edit(elem);
			ColorDragPart hit = ColorDragPart.NONE;
			if (l.sv.contains(event.pos))
			{
				hit = ColorDragPart.SV;
			}
			else if (l.hue.contains(event.pos))
			{
				hit = ColorDragPart.HUE;
			}
			else if (!self.hide_alpha && l.alpha.contains(event.pos))
			{
				hit = ColorDragPart.ALPHA;
			}
			if (hit == ColorDragPart.NONE) return true;
			self.dragging = hit;
			self.drag_start_color = self.value;
			self.update_from_point(elem, hit, event.pos);
			return true;
		case MOVE:
			if (self.dragging == ColorDragPart.NONE) return false;
			self.update_from_point(elem, self.dragging, event.pos);
			return true;
		case RELEASE:
			if (event.button != MouseButton.LEFT || self.dragging == ColorDragPart.NONE) return false;
			self.dragging = ColorDragPart.NONE;
			if (!color_equal(self.value, self.drag_start_color))
			{
				self.fire_commit(elem);
			}
			return true;
		default:
			return false;
	}
}

<*
 Handles hex text editing, drag cancellation with Esc, and arrow-key nudging.

 @param elem : `The element this widget is attached to.`
 @param event : `The key edge event.`
 @return `True when the event was consumed.`
*>
fn bool ColorPicker.on_key(&self, Element* elem, KeyEvent event) @dynamic
{
	if (self.disabled) return false;
	if (!self.editing)
	{
		if (event.down && event.key == Key.ESCAPE && self.dragging != ColorDragPart.NONE)
		{
			self.dragging = ColorDragPart.NONE;
			bool changed = !color_equal(self.value, self.drag_start_color);
			self.set_color(elem, self.drag_start_color);
			if (changed) self.fire_change(elem);
			return true;
		}
		if (!event.down) return false;
		Modifiers mods = elem.ui.input.modifiers();
		float step = 0.05f;
		switch (event.key)
		{
			case LEFT_ARROW:
				if (mods.shift)
				{
					self.hue = math::clamp(self.hue - 10.0f, 0.0f, 359.99f);
				}
				else
				{
					self.sat = math::clamp(self.sat - step, 0.0f, 1.0f);
				}
				self.apply_hsv(elem, true);
				self.fire_commit(elem);
				return true;
			case RIGHT_ARROW:
				if (mods.shift)
				{
					self.hue = math::clamp(self.hue + 10.0f, 0.0f, 359.99f);
				}
				else
				{
					self.sat = math::clamp(self.sat + step, 0.0f, 1.0f);
				}
				self.apply_hsv(elem, true);
				self.fire_commit(elem);
				return true;
			case UP_ARROW:
				if (mods.shift && !self.hide_alpha)
				{
					self.alpha = math::clamp(self.alpha + step, 0.0f, 1.0f);
				}
				else
				{
					self.val = math::clamp(self.val + step, 0.0f, 1.0f);
				}
				self.apply_hsv(elem, true);
				self.fire_commit(elem);
				return true;
			case DOWN_ARROW:
				if (mods.shift && !self.hide_alpha)
				{
					self.alpha = math::clamp(self.alpha - step, 0.0f, 1.0f);
				}
				else
				{
					self.val = math::clamp(self.val - step, 0.0f, 1.0f);
				}
				self.apply_hsv(elem, true);
				self.fire_commit(elem);
				return true;
			case RETURN:
			case KP_RETURN:
				self.enter_edit(elem);
				return true;
			default:
				return false;
		}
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
 Feeds typed hex digits while editing and commits on focus loss.

 @param elem : `The element this widget is attached to.`
 @param dt : `Seconds elapsed since the previous frame.`
*>
fn void ColorPicker.update(&self, Element* elem, float dt) @dynamic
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
