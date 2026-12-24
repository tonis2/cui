// Clipping: the GPU struct contract, emit's clip stack, nested intersection,
// hit-test gating and release hygiene. All headless — clip entries and clip
// ids are asserted straight off ui.canvas.
module cui_tests::clips;
import cui;
import cui_tests;
import std::math;
import std::core::test;

// The canary for CPU/GPU struct desync: Drawing and ClipEntry are byte-copied
// into buffers the shader reads with scalar layout, so their C3 sizes are part
// of the GPU contract (see src/render/canvas.c3). A mismatch here renders scrambled.
fn void gpu_struct_contract() @test
{
	test::eq(Drawing::size, 112);
	test::eq(ClipEntry::size, 80);
}

macro void eq_vec4(Vec4 got, Vec4 want)
{
	test::eq(got.x, want.x);
	test::eq(got.y, want.y);
	test::eq(got.z, want.z);
	test::eq(got.w, want.w);
}

// A Clip pushes one entry with its absolute rect + radii; drawings inside
// carry its slot, drawings outside stay on slot 0.
fn void emit_writes_clip_slots() @test
{
	Ui* ui = cui::new_ui(cui_tests::WINDOW);
	defer ui.free();

	Element* inside  = ui.@node((Rectangle) { .size = { 100, 50 } });
	Element* clip    = ui.@node((Clip) { .radii = { 8, 8, 8, 8 } }, inside);
	Element* outside = ui.@node((Rectangle) { .size = { 10, 10 } });
	ui.build(ui.@node((Stack) { }, clip, outside));
	ui.flush();

	test::eq(ui.canvas.clips.len(), 2);
	eq_vec4(ui.canvas.clips[1].rect, { 0, 0, 100, 50 });
	eq_vec4(ui.canvas.clips[1].radii, { 8, 8, 8, 8 });
	test::eq(ui.canvas.drawings[inside.first_drawing].clip_id, (uint)1);
	test::eq(ui.canvas.drawings[outside.first_drawing].clip_id, (uint)0);
}

// Nested clips intersect at emit: the inner entry's rect is bounded by the
// outer's, and the inner radii win.
fn void nested_clips_intersect() @test
{
	Ui* ui = cui::new_ui(cui_tests::WINDOW);
	defer ui.free();

	// The inner clip is shifted to {40, 20} under an absolute Stack, so its own
	// rect {40, 20, 340, 100} crosses the outer clip {0, 0, 300, 90} on both
	// axes; the recorded entry must be the intersection.
	Element* rect  = ui.@node((Rectangle) { .size = { 300, 80 } });
	Element* inner = ui.@node((Clip) { .radii = { 6, 6, 6, 6 } }, rect);
	Element* outer = ui.@node((Clip) { }, ui.@node((Stack) { .size = { 300, 90 } }, inner));
	inner.set_offset({ 40, 20 });
	ui.build(ui.@node((Stack) { }, outer));
	ui.flush();

	test::eq(ui.canvas.clips.len(), 3);
	eq_vec4(ui.canvas.clips[1].rect, { 0, 0, 300, 90 });
	eq_vec4(ui.canvas.clips[2].rect, { 40, 20, 300, 90 });
	eq_vec4(ui.canvas.clips[2].radii, { 6, 6, 6, 6 });
	test::eq(ui.canvas.drawings[rect.first_drawing].clip_id, (uint)2);
}

// A clip gates hit testing: a child hanging outside the clip rect is visible
// nowhere, so it must be hittable nowhere — while its inside part still hits.
fn void clip_gates_hit_testing() @test
{
	Ui* ui = cui::new_ui(cui_tests::WINDOW);
	defer ui.free();

	EventRecord rec;
	Element* probe = ui.@node((EventProbe) { .pref = { 60, 30 }, .rec = &rec });
	Element* clip  = ui.@node((Clip) { }, ui.@node((Stack) { .size = { 100, 50 } }, probe));
	probe.set_offset({ 80, 10 }); // probe rect {80,10}..{140,40}, clip ends at x=100
	ui.build(ui.@node((Stack) { }, clip));
	ui.flush();

	cui_tests::frame(ui, { 90, 20 });
	test::eq(ui.hovered == probe, true);

	cui_tests::frame(ui, { 120, 20 }); // inside the probe rect, outside the clip
	test::eq(ui.hovered == probe, false);
	test::eq(rec.leaves, 1);
}

// Releasing a clipping subtree leaves no stale entries or ids behind, and the
// recycled element doesn't clip.
fn void clip_resets_on_release() @test
{
	Ui* ui = cui::new_ui(cui_tests::WINDOW);
	defer ui.free();

	Element* clip   = ui.@node((Clip) { .radii = { 8, 8, 8, 8 } }, ui.@node((Rectangle) { .size = { 100, 50 } }));
	Element* keeper = ui.@node((Rectangle) { .size = { 10, 10 } });
	Element* root   = ui.@node((Stack) { }, clip, keeper);
	ui.build(root);
	ui.flush();
	test::eq(ui.canvas.clips.len(), 2);

	ui.unmount(clip);
	ui.flush();

	test::eq(ui.canvas.clips.len(), 1);
	foreach (drawing : ui.canvas.drawings) test::eq(drawing.clip_id, (uint)0);

	// The recycled element must not inherit the old clip state.
	Element* reused = ui.@node((Rectangle) { .size = { 5, 5 } });
	test::eq(reused == clip, true); // free-list handed the same slot back
	test::eq(reused.clips, false);
	root.append(reused); // attach so ui.free releases it
}

struct TightBox (Widget)
{
	Vec2 fixed;
}

fn Vec2 TightBox.layout(&self, Element* elem, Constraints constraints) @dynamic
{
	(void)constraints;
	if (elem.children.len() > 0) elem.layout_child(0, cui::tight(self.fixed));
	return self.fixed;
}

// Hidden subtrees emit no drawings, block hit testing, drop hover/focus, and
// suppress raise propagation; showing restores emitting and hit testing.
fn void hidden_skips_emit_hit_test_and_raise() @test
{
	Ui* ui = cui::new_ui(cui_tests::WINDOW);
	defer ui.free();

	EventRecord rec;
	Element* probe = ui.@node((EventProbe) { .pref = { 80, 40 }, .rec = &rec });
	probe.raised = true;
	Element* bg    = ui.@node((Rectangle) { .size = { 80, 40 } });
	Element* panel = ui.@node((Stack) { .size = { 80, 40 } }, bg, probe);
	Element* root  = ui.@node((Stack) { }, panel);
	ui.build(root);
	ui.flush();

	test::eq(panel.raise_path, true);
	test::gt(bg.drawing_count, (sz)0);
	cui_tests::frame(ui, { 20, 20 });
	test::eq(ui.hovered == probe, true);
	ui.focused = probe;

	panel.set_hidden(true);
	ui.flush();

	test::eq(panel.raise_path, false);
	test::eq(panel.drawing_count, (sz)0);
	test::eq(ui.canvas.drawings.len(), (sz)0);
	test::eq(ui.hovered == null, true);
	test::eq(ui.focused == probe, false);

	cui_tests::frame(ui, { 20, 20 });
	test::eq(ui.hovered == probe, false);
	test::eq(ui.hovered == root, true);

	panel.set_hidden(false);
	ui.flush();

	test::eq(panel.raise_path, true);
	test::gt(ui.canvas.drawings.len(), (sz)0);
	cui_tests::frame(ui, { 20, 20 });
	test::eq(ui.hovered == probe, true);
}

// Zero-sized Buttons and Labels must emit zero drawings so collapsed containers
// never bleed centered button labels or overflowed text at negative offsets.
fn void zero_size_button_and_label_emit_nothing() @test
{
	Ui* ui = cui::new_ui(cui_tests::WINDOW);
	defer ui.free();

	Element* btn0  = ui.@node((Button) { .label = "Ghost", .label_style = { .size = 14, .color = { 1, 1, 1, 1 } } });
	Element* btnw0 = ui.@node((Button) { .label = "Narrow", .label_style = { .size = 14, .color = { 1, 1, 1, 1 } } });
	Element* lbl0  = ui.@node((Label) { .text = "Hidden", .size = 14, .color = { 1, 1, 1, 1 } });
	Element* lblw0 = ui.@node((Label) { .text = "Flat", .size = 14, .color = { 1, 1, 1, 1 } });
	Element* root  = ui.@node((Stack) { },
		ui.@node((TightBox) { .fixed = { 0, 0 } }, btn0),
		ui.@node((TightBox) { .fixed = { 0, 30 } }, btnw0),
		ui.@node((TightBox) { .fixed = { 0, 0 } }, lbl0),
		ui.@node((TightBox) { .fixed = { 0, 30 } }, lblw0)
	);
	ui.build(root);
	ui.flush();

	test::eq(btn0.drawing_count, (sz)0);
	test::eq(btnw0.drawing_count, (sz)0);
	test::eq(lbl0.drawing_count, (sz)0);
	test::eq(lblw0.drawing_count, (sz)0);
	test::eq(ui.canvas.drawings.len(), (sz)0);
}
