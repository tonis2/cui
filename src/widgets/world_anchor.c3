<*
 3D-to-2D screen projection helper and HUD anchor widget for pinning UI
 markers (health bars, waypoints, nameplates) to world coordinates from
 `three.c3` or any engine.
*>
module cui::widgets;
import cui;
import std::math;

<*
 Shared camera matrix provided via `Ui.provide` and watched automatically by
 `WorldAnchor` widgets that do not supply their own `view_proj`.
*>
struct WorldCamera
{
	Matrix4f view_proj;
	bool ndc_y_down; // false = OpenGL Y-up NDC, true = Vulkan Y-down NDC
}

<*
 Result of projecting a 3D world coordinate into 2D UI viewport pixels.
*>
struct ProjectedPoint
{
	Vec2 screen; // pixel position in viewport space (edge-clamped when requested)
	float depth; // NDC z
	float angle; // direction angle from viewport center in radians (0 = +x)
	bool in_front; // true when clip.w > 1e-5
	bool off_screen; // true when behind camera or outside the padded viewport box
}

<*
 Projects a 3D world position through `view_proj` into viewport pixel space.
 Points behind the camera avoid negative-`w` inversion by computing edge-clamp
 directions directly from `(clip.x, ±clip.y)`.

 @param world_pos : `3D world coordinate.`
 @param view_proj : `Combined projection * view matrix.`
 @param viewport_size : `Target viewport width and height in pixels.`
 @param clamp_to_edge : `Clamp off-screen and behind-camera markers to the padded box.`
 @param edge_margin : `Inner margin in pixels used for off-screen tests and clamping.`
 @param ndc_y_down : `True when NDC +Y points downward (Vulkan), false for +Y up.`
 @return `Projected screen coordinates, depth, angle, and visibility flags.`
*>
fn ProjectedPoint project_world_point(
	Vec3 world_pos,
	Matrix4f view_proj,
	Vec2 viewport_size,
	bool clamp_to_edge = false,
	float edge_margin = 16.0f,
	bool ndc_y_down = false
)
{
	Vec4 clip = view_proj * (Vec4){ world_pos.x, world_pos.y, world_pos.z, 1.0f };
	bool in_front = clip.w > 1e-5f;
	Vec2 center = viewport_size * 0.5f;

	Vec2 screen = center;
	float depth = 1.0f;
	Vec2 dir;
	if (in_front)
	{
		float inv_w = 1.0f / clip.w;
		float ndc_x = clip.x * inv_w;
		float ndc_y = clip.y * inv_w;
		depth = clip.z * inv_w;
		screen = {
			(ndc_x * 0.5f + 0.5f) * viewport_size.x,
			(ndc_y_down ? (ndc_y * 0.5f + 0.5f) : (0.5f - ndc_y * 0.5f)) * viewport_size.y,
		};
		dir = screen - center;
	}
	else
	{
		dir = { clip.x, ndc_y_down ? clip.y : -clip.y };
		if (math::abs(dir.x) < 1e-5f && math::abs(dir.y) < 1e-5f)
		{
			dir = { 0.0f, 1.0f };
		}
	}

	float angle = math::atan2(dir.y, dir.x);
	float margin = math::clamp(edge_margin, 0.0f, math::min(center.x, center.y));
	float lo_x = margin;
	float hi_x = viewport_size.x - margin;
	float lo_y = margin;
	float hi_y = viewport_size.y - margin;

	bool off_screen = !in_front || screen.x < lo_x || screen.x > hi_x || screen.y < lo_y || screen.y > hi_y;
	if (clamp_to_edge && off_screen)
	{
		float half_w = math::max(center.x - margin, 0.0f);
		float half_h = math::max(center.y - margin, 0.0f);
		float tx = math::abs(dir.x) > 1e-5f ? half_w / math::abs(dir.x) : float::max;
		float ty = math::abs(dir.y) > 1e-5f ? half_h / math::abs(dir.y) : float::max;
		float t = math::min(tx, ty);
		screen = center + dir * t;
	}

	return {
		.screen = screen,
		.depth = depth,
		.angle = angle,
		.in_front = in_front,
		.off_screen = off_screen,
	};
}

<*
 Alignment of a `WorldAnchor` child relative to its projected point.
*>
enum MarkerAlign : char
{
	CENTER,
	START,
	END,
}

fn float marker_align_offset(float size, MarkerAlign align) @local
{
	switch (align)
	{
		case CENTER: return size * 0.5f;
		case START: return 0.0f;
		case END: return size;
	}
}

<*
 Transparent overlay element that pins its children to a projected 3D world
 position. Watches `WorldCamera` automatically when `has_matrix` is false.
*>
struct WorldAnchor (Widget)
{
	Vec3 world_pos;
	Matrix4f view_proj;
	bool has_matrix; // true to use `self.view_proj` instead of watched `WorldCamera`
	bool ndc_y_down;
	MarkerAlign align_x;
	MarkerAlign align_y;
	Vec2 screen_offset;
	bool clamp_to_edge;
	float edge_margin; // 0 uses 0 px; pass e.g. 16.0 for inset edge indicators
	bool hide_off_screen;
	ProjectedPoint projected;
}

fn void WorldAnchor.mount(&self, Element* elem) @dynamic
{
	elem.ignores_pointer = true;
}

<*
 Projects `world_pos` and places (or hides) all children relative to the
 projected pixel coordinate.

 @param elem : `The element this widget is attached to.`
 @param constraints : `The size range offered by the parent.`
 @return `The offered maximum size.`
*>
fn Vec2 WorldAnchor.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	elem.ignores_pointer = true;
	Vec2 own = constraints.max;

	Matrix4f vp;
	bool y_down = self.ndc_y_down;
	if (self.has_matrix)
	{
		vp = self.view_proj;
	}
	else if (try cam = elem.watch(WorldCamera))
	{
		vp = cam.view_proj;
		y_down = cam.ndc_y_down;
	}
	else
	{
		foreach (child : elem.children) child.set_hidden(true);
		self.projected = { .off_screen = true };
		return own;
	}

	self.projected = project_world_point(
		self.world_pos,
		vp,
		own,
		self.clamp_to_edge,
		self.edge_margin,
		y_down
	);
	bool hide = !self.clamp_to_edge && (!self.projected.in_front || (self.hide_off_screen && self.projected.off_screen));
	for (sz i = 0; i < elem.children.len(); i++)
	{
		Element* child = elem.children[i];
		child.set_hidden(hide);
		if (hide) continue;
		Vec2 child_sz = elem.layout_child(i, cui::loose(own));
		Vec2 pos = self.projected.screen + self.screen_offset - (Vec2){
			marker_align_offset(child_sz.x, self.align_x),
			marker_align_offset(child_sz.y, self.align_y),
		};
		elem.place_child(i, pos);
	}
	return own;
}
