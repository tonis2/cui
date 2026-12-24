<*
 Progress and gauge widgets: linear/segmented `ProgressBar` (with optional
 trailing ghost fill and gradient) and circular `RadialGauge`.
*>
module cui::widgets;
import cui;
import std::math;

<*
 Visual style for `ProgressBar`. A zero `height` selects the active `Theme` or
 `DEFAULT_PROGRESS_BAR_STYLE` wholesale.
*>
struct ProgressBarStyle
{
	Color track;
	Color fill;
	Color fill_end; // alpha > 0 draws a horizontal gradient from `fill` to `fill_end`
	Color ghost; // trailing/damage ghost fill behind `value`
	Color border;
	Color text;
	Vec4 border_radius;
	float border_width;
	FontId font;
	float text_size;
	float height; // 0 = resolve from Theme or DEFAULT_PROGRESS_BAR_STYLE
	float segment_gap;
}

const ProgressBarStyle DEFAULT_PROGRESS_BAR_STYLE = {
	.track = { 0.20, 0.22, 0.28, 1.0 },
	.fill = { 0.95, 0.60, 0.20, 1.0 },
	.fill_end = { 1.0, 0.70, 0.34, 1.0 },
	.ghost = { 0.95, 0.60, 0.20, 0.35 },
	.border = { 0.28, 0.30, 0.38, 1.0 },
	.text = { 0.05, 0.06, 0.09, 1.0 },
	.border_radius = { 6.0, 6.0, 6.0, 6.0 },
	.border_width = 0.0,
	.text_size = 12.0,
	.height = 18.0,
	.segment_gap = 3.0,
};

<*
 Returns this style when `height > 0`, otherwise `DEFAULT_PROGRESS_BAR_STYLE`.
*>
fn ProgressBarStyle ProgressBarStyle.resolved(self)
{
	return self.height > 0.0f ? self : DEFAULT_PROGRESS_BAR_STYLE;
}

<*
 Returns this style when `height > 0`, otherwise the watched `Theme` style or
 `DEFAULT_PROGRESS_BAR_STYLE`.

 @param elem : `The element querying the style.`
*>
fn ProgressBarStyle ProgressBarStyle.resolved_for(self, Element* elem)
{
	if (self.height > 0.0f) return self;
	if (try theme = theme_of(elem)) return theme.progress_bar_style();
	return DEFAULT_PROGRESS_BAR_STYLE;
}

<*
 Horizontal progress, health, or segmented meter bar.
*>
struct ProgressBar (Widget)
{
	float value; // normalized [0, 1]
	float ghost; // optional trailing fill in [0, 1] drawn behind `value`
	uint segments; // <= 1 = continuous, > 1 = discrete pips
	String label; // optional centered label; borrowed
	Vec2 size; // x == 0 fills width; y == 0 uses style.height
	ProgressBarStyle style;
}

<*
 Sizes width to fill when zero and height to `style.height` when zero.

 @param elem : `The element this widget is attached to.`
 @param constraints : `The size range offered by the parent.`
 @return `The resolved bar size.`
*>
fn Vec2 ProgressBar.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	ProgressBarStyle s = self.style.resolved_for(elem);
	return constraints.constrain(
		{
			self.size.x > 0.0f ? self.size.x : constraints.max.x,
			self.size.y > 0.0f ? self.size.y : s.height,
		}
	);
}

<*
 Paints the bar track, optional ghost fill, primary fill, and centered label.

 @param elem : `The element this widget is attached to.`
 @param painter : `The painter collecting this element's drawings.`
*>
fn void ProgressBar.paint(&self, Element* elem, Painter* painter) @dynamic
{
	ProgressBarStyle s = self.style.resolved_for(elem);
	if (elem.size.x <= 0.0f || elem.size.y <= 0.0f) return;

	float v = math::clamp(self.value, 0.0f, 1.0f);
	float g = math::clamp(self.ghost, 0.0f, 1.0f);

	if (self.segments > 1)
	{
		float total_gap = s.segment_gap * (float)(self.segments - 1);
		float seg_w = math::max((elem.size.x - total_gap) / (float)self.segments, 0.0f);
		float filled = v * (float)self.segments;
		float ghosted = g * (float)self.segments;
		for (uint i = 0; i < self.segments; i++)
		{
			float x = (float)i * (seg_w + s.segment_gap);
			Color c = s.track;
			if ((float)i < filled)
			{
				c = s.fill;
			}
			else if ((float)i < ghosted)
			{
				c = s.ghost;
			}
			painter.rect(
				{ x, 0.0f },
				{ seg_w, elem.size.y },
				{
					.color = c,
					.border_color = s.border,
					.border_width = s.border_width,
					.border_radius = s.border_radius,
				}
			);
		}
	}
	else
	{
		painter.rect(
			{ 0.0f, 0.0f },
			elem.size,
			{
				.color = s.track,
				.border_color = s.border,
				.border_width = s.border_width,
				.border_radius = s.border_radius,
			}
		);
		if (g > v)
		{
			painter.rect(
				{ 0.0f, 0.0f },
				{ elem.size.x * g, elem.size.y },
				{ .color = s.ghost, .border_radius = s.border_radius }
			);
		}
		if (v > 0.0f)
		{
			Vec2 fill_size = { elem.size.x * v, elem.size.y };
			if (((Vec4)s.fill_end).w > 0.0f)
			{
				painter.linear_gradient({ 0.0f, 0.0f }, fill_size, s.fill, s.fill_end, 0.0f, s.border_radius);
			}
			else
			{
				painter.rect({ 0.0f, 0.0f }, fill_size, { .color = s.fill, .border_radius = s.border_radius });
			}
		}
	}

	if (self.label.len == 0) return;
	Vec2 text = elem.ui.text.measure(s.font, self.label, s.text_size);
	painter.text((elem.size - text) * 0.5f, self.label, { .font = s.font, .size = s.text_size, .color = s.text });
}

// ---------------------------------------------------------------------------

<*
 Visual style for `RadialGauge`. A zero `diameter` selects the active `Theme`
 or `DEFAULT_RADIAL_GAUGE_STYLE` wholesale.
*>
struct RadialGaugeStyle
{
	Color track;
	Color fill;
	Color text;
	FontId font;
	float text_size;
	float diameter; // 0 = resolve from Theme or DEFAULT_RADIAL_GAUGE_STYLE
	float thickness;
}

const RadialGaugeStyle DEFAULT_RADIAL_GAUGE_STYLE = {
	.track = { 0.20, 0.22, 0.28, 1.0 },
	.fill = { 0.95, 0.60, 0.20, 1.0 },
	.text = { 0.92, 0.93, 0.95, 1.0 },
	.text_size = 13.0,
	.diameter = 64.0,
	.thickness = 6.0,
};

<*
 Returns this style when `diameter > 0`, otherwise `DEFAULT_RADIAL_GAUGE_STYLE`.
*>
fn RadialGaugeStyle RadialGaugeStyle.resolved(self)
{
	return self.diameter > 0.0f ? self : DEFAULT_RADIAL_GAUGE_STYLE;
}

<*
 Returns this style when `diameter > 0`, otherwise the watched `Theme` style
 or `DEFAULT_RADIAL_GAUGE_STYLE`.

 @param elem : `The element querying the style.`
*>
fn RadialGaugeStyle RadialGaugeStyle.resolved_for(self, Element* elem)
{
	if (self.diameter > 0.0f) return self;
	if (try theme = theme_of(elem)) return theme.radial_gauge_style();
	return DEFAULT_RADIAL_GAUGE_STYLE;
}

<*
 Circular progress or cooldown ring rendered with `Painter.arc`.
*>
struct RadialGauge (Widget)
{
	float value; // normalized [0, 1]
	float start_angle; // radians used when `custom_start` is true
	bool custom_start; // false = start at 12 o'clock (-HALF_PI)
	String label; // optional centered label; borrowed
	Vec2 size; // per axis: 0 = style.diameter
	RadialGaugeStyle style;
}

<*
 Sizes to `size` per axis, falling back to `style.diameter`.

 @param elem : `The element this widget is attached to.`
 @param constraints : `The size range offered by the parent.`
 @return `The resolved gauge size.`
*>
fn Vec2 RadialGauge.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	RadialGaugeStyle s = self.style.resolved_for(elem);
	return constraints.constrain(
		{
			self.size.x > 0.0f ? self.size.x : s.diameter,
			self.size.y > 0.0f ? self.size.y : s.diameter,
		}
	);
}

<*
 Paints the background track ring, foreground arc, and optional centered label.

 @param elem : `The element this widget is attached to.`
 @param painter : `The painter collecting this element's drawings.`
*>
fn void RadialGauge.paint(&self, Element* elem, Painter* painter) @dynamic
{
	RadialGaugeStyle s = self.style.resolved_for(elem);
	if (elem.size.x <= 0.0f || elem.size.y <= 0.0f) return;

	float v = math::clamp(self.value, 0.0f, 1.0f);
	float side = math::min(elem.size.x, elem.size.y);
	float thickness = math::min(s.thickness, side * 0.5f);
	float radius = math::max(side * 0.5f - thickness * 0.5f, 0.0f);
	Vec2 center = elem.size * 0.5f;

	painter.arc(center, radius, 0.0f, (float)math::PI * 2.0f, thickness, s.track);
	if (v > 0.0f)
	{
		float start = self.custom_start ? self.start_angle : -(float)math::HALF_PI;
		painter.arc(center, radius, start, v * (float)math::PI * 2.0f, thickness, s.fill);
	}

	if (self.label.len == 0) return;
	Vec2 text = elem.ui.text.measure(s.font, self.label, s.text_size);
	painter.text(center - text * 0.5f, self.label, { .font = s.font, .size = s.text_size, .color = s.text });
}
