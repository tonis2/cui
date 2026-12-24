<*
 Multi-span inline text with per-span colors, fonts, sizes, SDF outlines,
 drop shadows, inline SVG icons, word wrapping, and layout-stable typewriter
 reveal.
*>
module cui::widgets;
import cui;
import std::collections::list;
import std::math;

<*
 One inline segment of a `RichText` run. Set `icon` (SVG text) for an inline
 icon, or `text` for a UTF-8 text span; zero style fields inherit from the
 enclosing `RichText`.
*>
struct TextSpan
{
	String text; // borrowed UTF-8 text
	String icon; // borrowed SVG text; takes precedence when non-empty
	Color color;
	FontId font;
	float size;
	float icon_size; // 0 uses resolved text size
	float outline_width;
	Color outline_color;
	Vec2 shadow_offset;
	Color shadow_color;
}

<*
 Inline formatted text widget with optional typewriter character reveal.
*>
struct RichText (Widget)
{
	TextSpan[] spans; // borrowed; must outlive the element
	FontId font;
	float size; // 0 uses Theme.text_size or DEFAULT_TEXT_SIZE
	Color color; // zero alpha uses Theme.text or WHITE
	float line_spacing; // extra pixels added between wrapped lines
	float outline_width;
	Color outline_color;
	Vec2 shadow_offset;
	Color shadow_color;
	bool no_wrap;
	bool typewriter; // when true, paint clips output to `visible_chars`
	usz visible_chars;
	float chars_per_sec; // > 0 auto-advances typewriter reveal in update()
	float reveal_accum;
}

fn uint rich_decode_rune(String s, usz* i) @local
{
	char c = s[*i];
	if (c < 0x80)
	{
		(*i)++;
		return c;
	}
	uint cp;
	usz extra;
	switch
	{
		case (c & 0xe0) == 0xc0:
			cp = c & 0x1f;
			extra = 1;
		case (c & 0xf0) == 0xe0:
			cp = c & 0x0f;
			extra = 2;
		case (c & 0xf8) == 0xf0:
			cp = c & 0x07;
			extra = 3;
		default:
			(*i)++;
			return 0xfffd;
	}
	if (*i + extra >= s.len)
	{
		*i = s.len;
		return 0xfffd;
	}
	for (usz k = 1; k <= extra; k++)
	{
		char cc = s[*i + k];
		if ((cc & 0xc0) != 0x80)
		{
			(*i)++;
			return 0xfffd;
		}
		cp = (cp << 6) | (cc & 0x3f);
	}
	*i += extra + 1;
	return cp;
}

fn usz rich_count_runes(String s) @local
{
	usz count = 0;
	usz i = 0;
	while (i < s.len)
	{
		char c = s[i];
		(void)rich_decode_rune(s, &i);
		if (c != '\n') count++;
	}
	return count;
}

fn usz rich_prefix_bytes(String s, usz max_runes, usz* used) @local
{
	usz i = 0;
	usz n = 0;
	while (i < s.len && n < max_runes)
	{
		(void)rich_decode_rune(s, &i);
		n++;
	}
	*used = n;
	return i;
}

struct RichToken @local
{
	String text;
	String icon;
	TextStyle style;
	float icon_size;
	float width;
	float height;
	float ascent;
	usz chars;
	bool newline;
	bool is_space;
}

<*
 Total revealable characters across all spans (UTF-8 runes excluding `\n`,
 plus 1 per icon span).
*>
fn usz RichText.total_chars(&self)
{
	usz total = 0;
	foreach (span : self.spans)
	{
		if (span.icon.len > 0)
		{
			total++;
		}
		else if (span.text.len > 0)
		{
			total += rich_count_runes(span.text);
		}
	}
	return total;
}

<*
 Whether all characters are currently revealed (always true when `typewriter` is false).
*>
fn bool RichText.is_revealed(&self) => !self.typewriter || self.visible_chars >= self.total_chars();

<*
 Starts (or restarts) typewriter reveal from zero characters.

 @param elem : `The RichText element.`
 @param chars_per_sec : `Reveal speed (> 0 overwrites self.chars_per_sec).`
*>
fn void RichText.start_typewriter(&self, Element* elem, float chars_per_sec = 0.0f)
{
	self.typewriter = true;
	self.visible_chars = 0;
	self.reveal_accum = 0.0f;
	if (chars_per_sec > 0.0f) self.chars_per_sec = chars_per_sec;
	elem.request_paint();
	elem.ui.request_frame();
}

<*
 Immediately reveals every character without changing layout bounds.

 @param elem : `The RichText element.`
*>
fn void RichText.reveal_all(&self, Element* elem)
{
	self.visible_chars = self.total_chars();
	self.reveal_accum = 0.0f;
	elem.request_paint();
}

fn TextStyle RichText.resolve_span_style(&self, Element* elem, TextSpan span, FontId base_font, float base_size, Color base_color)
{
	return {
		.font = span.font > 0 ? span.font : base_font,
		.size = span.size > 0.0f ? span.size : base_size,
		.color = ((Vec4)span.color).w > 0.0f ? span.color : base_color,
		.outline_width = span.outline_width > 0.0f ? span.outline_width : self.outline_width,
		.outline_color = ((Vec4)span.outline_color).w > 0.0f ? span.outline_color : self.outline_color,
		.shadow_offset = (span.shadow_offset.x != 0.0f || span.shadow_offset.y != 0.0f) ? span.shadow_offset : self.shadow_offset,
		.shadow_color = ((Vec4)span.shadow_color).w > 0.0f ? span.shadow_color : self.shadow_color,
	};
}

fn void RichText.emit_line(
	&self,
	RichToken[] line,
	float y,
	float line_h,
	float line_ascent,
	Painter* painter,
	usz* rem_chars
)
{
	if (painter == null) return;
	float x = 0.0f;
	foreach (tok : line)
	{
		if (self.typewriter && *rem_chars == 0) return;
		if (tok.icon.len > 0)
		{
			painter.icon({ x + tok.width * 0.5f, y + line_h * 0.5f }, tok.icon_size, tok.icon, tok.style.color);
			if (self.typewriter) (*rem_chars)--;
			x += tok.width;
			continue;
		}
		if (tok.text.len == 0) continue;
		if (!self.typewriter)
		{
			painter.text({ x, y + line_ascent - tok.ascent }, tok.text, tok.style);
		}
		else
		{
			usz used = 0;
			usz bytes = rich_prefix_bytes(tok.text, *rem_chars, &used);
			if (bytes > 0)
			{
				painter.text({ x, y + line_ascent - tok.ascent }, tok.text[:bytes], tok.style);
			}
			*rem_chars -= used;
		}
		x += tok.width;
	}
}

fn Vec2 RichText.flow(&self, Element* elem, float max_w, Painter* painter)
{
	FontId base_font = self.font;
	float base_size = self.size;
	Color base_color = self.color;
	if (base_font == 0 || base_size <= 0.0f || ((Vec4)base_color).w == 0.0f)
	{
		if (try theme = theme_of(elem))
		{
			if (base_font == 0) base_font = theme.font;
			if (base_size <= 0.0f) base_size = theme.base_text_size();
			if (((Vec4)base_color).w == 0.0f) base_color = theme.text;
		}
	}
	if (base_size <= 0.0f) base_size = cui::DEFAULT_TEXT_SIZE;
	if (((Vec4)base_color).w == 0.0f) base_color = cui::WHITE;

	bool wrap = !self.no_wrap && max_w > 0.0f && max_w < cui::UNBOUNDED * 0.5f;
	float default_line_h = elem.ui.text.measure(base_font, "", base_size).y;

	@pool()
	{
		List{RichToken} tokens;
		tokens.tinit();

		foreach (span : self.spans)
		{
			TextStyle st = self.resolve_span_style(elem, span, base_font, base_size, base_color);
			if (span.icon.len > 0)
			{
				float isz = span.icon_size > 0.0f ? span.icon_size : st.size;
				tokens.push(
					{
						.icon = span.icon,
						.style = st,
						.icon_size = isz,
						.width = isz,
						.height = isz,
						.chars = 1,
					}
				);
				continue;
			}
			float ascent = elem.ui.text.ascent(st.font, st.size);
			String s = span.text;
			usz i = 0;
			while (i < s.len)
			{
				if (s[i] == '\n')
				{
					tokens.push({ .newline = true, .height = elem.ui.text.measure(st.font, "", st.size).y, .ascent = ascent });
					i++;
					continue;
				}
				bool is_sp = s[i] == ' ';
				usz start = i;
				while (i < s.len && s[i] != '\n' && (s[i] == ' ') == is_sp) i++;
				String piece = s[start..i - 1];
				Vec2 m = elem.ui.text.measure(st.font, piece, st.size);
				tokens.push(
					{
						.text = piece,
						.style = st,
						.width = m.x,
						.height = m.y,
						.ascent = ascent,
						.chars = rich_count_runes(piece),
						.is_space = is_sp,
					}
				);
			}
		}

		List{RichToken} line;
		line.tinit();
		float line_w = 0.0f;
		float line_h = 0.0f;
		float line_ascent = 0.0f;
		float total_w = 0.0f;
		float y = 0.0f;
		usz rem = self.visible_chars;
		bool any_line = false;

		for (sz ti = 0; ti < tokens.len(); ti++)
		{
			RichToken tok = tokens[ti];
			if (tok.newline)
			{
				float lh = line_h > 0.0f ? line_h : (tok.height > 0.0f ? tok.height : default_line_h);
				self.emit_line(line.array_view(), y, lh, line_ascent, painter, &rem);
				total_w = math::max(total_w, line_w);
				y += lh + self.line_spacing;
				line.clear();
				line_w = 0.0f;
				line_h = 0.0f;
				line_ascent = 0.0f;
				any_line = true;
				continue;
			}

			if (wrap && line_w > 0.0f && line_w + tok.width > max_w)
			{
				// Wrap before this token; drop a wrapping space token at the line break.
				float lh = line_h > 0.0f ? line_h : default_line_h;
				self.emit_line(line.array_view(), y, lh, line_ascent, painter, &rem);
				total_w = math::max(total_w, line_w);
				y += lh + self.line_spacing;
				line.clear();
				line_w = 0.0f;
				line_h = 0.0f;
				line_ascent = 0.0f;
				any_line = true;
				if (tok.is_space) continue;
			}

			if (wrap && line_w == 0.0f && tok.text.len > 0 && !tok.is_space && tok.width > max_w)
			{
				// Split an overlong word mid-word, consuming at least one UTF-8 rune.
				String rest = tok.text;
				while (rest.len > 0)
				{
					usz keep = elem.ui.text.fit(tok.style.font, rest, tok.style.size, max_w);
					if (keep == 0)
					{
						(void)rich_decode_rune(rest, &keep);
					}
					String chunk = rest[:keep];
					Vec2 cm = elem.ui.text.measure(tok.style.font, chunk, tok.style.size);
					RichToken ct = tok;
					ct.text = chunk;
					ct.width = cm.x;
					ct.height = cm.y;
					ct.chars = rich_count_runes(chunk);
					line.push(ct);
					line_w = cm.x;
					line_h = math::max(line_h, cm.y);
					line_ascent = math::max(line_ascent, ct.ascent);
					rest = rest[keep..];
					if (rest.len > 0)
					{
						self.emit_line(line.array_view(), y, line_h, line_ascent, painter, &rem);
						total_w = math::max(total_w, line_w);
						y += line_h + self.line_spacing;
						line.clear();
						line_w = 0.0f;
						line_h = 0.0f;
						line_ascent = 0.0f;
						any_line = true;
					}
				}
				continue;
			}

			line.push(tok);
			line_w += tok.width;
			line_h = math::max(line_h, tok.height);
			line_ascent = math::max(line_ascent, tok.ascent);
		}

		if (line.len() > 0 || !any_line)
		{
			float lh = line_h > 0.0f ? line_h : default_line_h;
			self.emit_line(line.array_view(), y, lh, line_ascent, painter, &rem);
			total_w = math::max(total_w, line_w);
			y += lh;
		}
		else if (y > self.line_spacing)
		{
			y -= self.line_spacing;
		}
		return { total_w, y };
	};
}

fn void RichText.mount(&self, Element* elem) @dynamic
{
	elem.ignores_pointer = true;
}

<*
 Measures the full formatted text (ignoring `visible_chars`) so typewriter
 reveal never shifts layout.

 @param elem : `The element this widget is attached to.`
 @param constraints : `The size range offered by the parent.`
 @return `The full wrapped size clamped to constraints.`
*>
fn Vec2 RichText.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	return constraints.constrain(self.flow(elem, constraints.max.x, null));
}

<*
 Draws all spans aligned per-line on their baseline, clipped to `visible_chars`
 when `typewriter` is true.

 @param elem : `The element this widget is attached to.`
 @param painter : `The painter collecting this element's drawings.`
*>
fn void RichText.paint(&self, Element* elem, Painter* painter) @dynamic
{
	if (elem.size.x <= 0.0f || elem.size.y <= 0.0f) return;
	(void)self.flow(elem, elem.size.x, painter);
}

<*
 Advances typewriter reveal when `typewriter` is true and `chars_per_sec > 0`.

 @param elem : `The element this widget is attached to.`
 @param dt : `Seconds elapsed since the previous frame.`
*>
fn void RichText.update(&self, Element* elem, float dt) @dynamic
{
	if (!self.typewriter || self.chars_per_sec <= 0.0f) return;
	usz total = self.total_chars();
	if (self.visible_chars >= total) return;

	self.reveal_accum += dt * self.chars_per_sec;
	usz add = (usz)self.reveal_accum;
	if (add > 0)
	{
		self.reveal_accum -= (float)add;
		usz next = self.visible_chars + add;
		if (next > total) next = total;
		self.visible_chars = next;
		elem.request_paint();
	}
	if (self.visible_chars < total) elem.ui.request_frame();
}
