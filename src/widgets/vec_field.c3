<*
 Multi-component numeric inspector row composed from `DragFloat` fields for
 `Vec2`, `Vec3`, and `Vec4` values.
*>
module cui::widgets;
import cui;
import std::math;

const Color VEC_AXIS_X = { 0.85, 0.28, 0.28, 1.0 };
const Color VEC_AXIS_Y = { 0.32, 0.76, 0.36, 1.0 };
const Color VEC_AXIS_Z = { 0.28, 0.56, 0.92, 1.0 };
const Color VEC_AXIS_W = { 0.72, 0.44, 0.88, 1.0 };

const String[4] DEFAULT_VEC_LABELS @local = { "X", "Y", "Z", "W" };
const Color[4] DEFAULT_VEC_ACCENTS @local = { VEC_AXIS_X, VEC_AXIS_Y, VEC_AXIS_Z, VEC_AXIS_W };

<*
 Callback invoked when a `VecField` component changes or commits.
*>
alias OnVecChange = fn void(Ui* ui, Vec4 value);
alias OnVecChangeElem = fn void(Element* elem, Vec4 value);

<*
 Row of 2, 3, or 4 equal-width `DragFloat` inputs sharing bounds, step, and style.
*>
struct VecField (Widget)
{
	String label; // optional leading row caption; borrowed
	float label_width; // fixed width for caption column when > 0
	uint components; // 0 = 3; otherwise clamped to 2..4
	Vec4 value;
	float min; // bounded when min < max
	float max;
	float speed;
	float step;
	uint decimals;
	String suffix;
	String[4] axis_labels; // empty entry falls back to X/Y/Z/W unless no_axis_labels
	bool no_axis_labels;
	Color[4] axis_accents; // zero-alpha entry falls back to RGBW unless no_axis_accents
	bool no_axis_accents;
	bool disabled;
	float gap; // <= 0 uses 4.0 px
	Vec2 size; // per axis: 0 = wrap/fill via Row
	DragFloatStyle style;
	OnVecChange on_change;
	OnVecChange on_commit;
	OnVecChangeElem on_change_elem;
	OnVecChangeElem on_commit_elem;
}

<*
 Resolved component count in [2, 4] (0 defaults to 3).

 @return `Number of active DragFloat inputs.`
*>
fn uint VecField.count(self)
{
	if (self.components == 0) return 3;
	return math::clamp(self.components, 2u, 4u);
}

<*
 First two components as a `Vec2`.
*>
fn Vec2 VecField.vec2(self) => { self.value.x, self.value.y };

<*
 First three components as a `Vec3`.
*>
fn Vec3 VecField.vec3(self) => { self.value.x, self.value.y, self.value.z };

<*
 All four components as a `Vec4`.
*>
fn Vec4 VecField.vec4(self) => self.value;

fn void vec_field_axis_change(Element* axis_elem, float v) @local
{
	Element* host = axis_elem.ancestor(VecField);
	if (!host) return;
	VecField* vf = host.widget_as(VecField);
	if (axis_elem.tag >= 4) return;
	vf.value[axis_elem.tag] = v;
	if (vf.on_change) vf.on_change(axis_elem.ui, vf.value);
	if (vf.on_change_elem) vf.on_change_elem(host, vf.value);
}

fn void vec_field_axis_commit(Element* axis_elem, float v) @local
{
	Element* host = axis_elem.ancestor(VecField);
	if (!host) return;
	VecField* vf = host.widget_as(VecField);
	if (axis_elem.tag >= 4) return;
	vf.value[axis_elem.tag] = v;
	if (vf.on_commit) vf.on_commit(axis_elem.ui, vf.value);
	if (vf.on_commit_elem) vf.on_commit_elem(host, vf.value);
}

<*
 Updates `value` and patches built child `DragFloat` widgets in place without rebuilding.

 @param elem : `The VecField element.`
 @param v : `New vector components.`
*>
fn void VecField.set_value(&self, Element* elem, Vec4 v)
{
	self.value = v;
	if (elem.children.len() == 0) return;
	Element* row = elem.children[0];
	foreach (child : row.children)
	{
		if (!child.is_widget(Expanded) || child.children.len() == 0) continue;
		Element* inner = child.children[0];
		if (!inner.is_widget(DragFloat) || inner.tag >= 4) continue;
		DragFloat* df = inner.widget_as(DragFloat);
		if (df.value != v[inner.tag])
		{
			df.value = v[inner.tag];
			inner.request_paint();
		}
	}
}

<*
 Builds a `Row` containing the optional caption and `count()` expanded `DragFloat` inputs.

 @param elem : `The element this widget is attached to.`
 @return `The built Row subtree.`
*>
fn Element* VecField.build(&self, Element* elem) @dynamic
{
	uint n = self.count();
	float gap = self.gap > 0.0f ? self.gap : 4.0f;
	DragFloatStyle s = self.style.resolved_for(elem);

	return @subtree(elem.ui)
	{
		@tree((Row) { .gap = gap, .size = self.size, .cross_align = CrossAlign.CENTER })
		{
			if (self.label.len > 0)
			{
				if (self.label_width > 0.0f)
				{
					@tree((Row) { .size = { self.label_width, 0.0f }, .cross_align = CrossAlign.CENTER })
					{
						@node((Label) { .text = self.label, .font = s.font, .size = s.text_size, .color = s.text });
					};
				}
				else
				{
					@node((Label) { .text = self.label, .font = s.font, .size = s.text_size, .color = s.text });
				}
			}
			for (uint i = 0; i < n; i++)
			{
				String axis_lbl = "";
				if (!self.no_axis_labels)
				{
					axis_lbl = self.axis_labels[i].len > 0 ? self.axis_labels[i] : DEFAULT_VEC_LABELS[i];
				}
				Color axis_col = { };
				if (!self.no_axis_accents)
				{
					axis_col = ((Vec4)self.axis_accents[i]).w > 0.0f ? self.axis_accents[i] : DEFAULT_VEC_ACCENTS[i];
				}
				@tree((Expanded) { .flex = 1.0f })
				{
					@node(
						(DragFloat) {
							.label = axis_lbl,
							.suffix = self.suffix,
							.accent = axis_col,
							.value = self.value[i],
							.min = self.min,
							.max = self.max,
							.speed = self.speed,
							.step = self.step,
							.decimals = self.decimals,
							.disabled = self.disabled,
							.style = self.style,
							.on_change_elem = &vec_field_axis_change,
							.on_commit_elem = &vec_field_axis_commit,
						}
					).with_tag((usz)i);
				};
			}
		};
	};
}
