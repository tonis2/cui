// Spring/Tween/Animated motion and upgraded 2D/draggable Scroll tests.
module cui_tests::motion_scroll;
import cui;
import cui_tests;
import std::core::test;
import std::math;

fn void spring_converges_stably_and_tween_eases() @test
{
	Spring s = { .value = 0.0, .target = 100.0 };
	for (int i = 0; i < 120; i++)
	{
		(void)s.step(0.05f); // large dt exercises sub-stepping stability
	}
	test::@check(s.settled());
	test::eq_approx(s.value, 100.0, 3);
	test::@check(!s.step(0.016f));

	Tween tw;
	tw.start(10.0, 50.0, 1.0, &cui::ease_out_cubic);
	test::eq_approx(tw.value(), 10.0, 4);
	test::@check(tw.step(0.5f));
	test::eq_approx(tw.value(), 45.0, 3); // ease_out_cubic(0.5) = 0.875 -> 10 + 40*0.875 = 45
	test::@check(!tw.step(0.6f));
	test::eq_approx(tw.value(), 50.0, 4);
}

fn void animated_wakes_while_moving_and_sleeps_when_settled() @test
{
	Ui* ui = cui::new_ui({ 300.0, 200.0 });
	defer ui.free();

	Element* anim = ui.@node(
		(Animated) {
			.offset = { 0, 0 },
			.scale = 1.0,
			.opacity = 1.0,
			.animate_opacity = true,
		},
		ui.@node((Rectangle) { .size = { 40, 40 }, .style = { .color = cui::WHITE } })
	);
	ui.build(ui.@node((Stack) { }, anim));
	ui.flush();

	// First tick snaps to initial targets.
	cui_tests::frame(ui, { 0, 0 });
	ui.frame_requested = false;
	cui_tests::frame(ui, { 0, 0 });
	test::@check(!ui.frame_requested);

	// Changing target wakes ON_DEMAND until settled.
	Animated* a = anim.widget_as(Animated);
	a.offset = { 50.0, 0.0 };
	a.opacity = 0.25;
	cui_tests::frame(ui, { 0, 0 });
	test::@check(ui.frame_requested);
	test::@check(anim.opacity < 1.0f && anim.opacity > 0.25f);

	for (int i = 0; i < 120; i++)
	{
		ui.frame_requested = false;
		ui.process_input({ }, 0.05f);
	}
	test::eq_approx(a.sx.value, 50.0, 3);
	test::eq_approx(anim.opacity, 0.25, 3);
	test::@check(!ui.frame_requested);
}

fn void scroll_2d_wheel_shift_wheel_and_thumb_dragging() @test
{
	Ui* ui = cui::new_ui({ 200.0, 200.0 });
	defer ui.free();

	Element* content = ui.@node((Rectangle) { .size = { 400, 400 } });
	Element* scroll  = ui.@node((Scroll) { .size = { 100, 100 }, .horizontal = true }, content);
	Scroll* sw = scroll.widget_as(Scroll);
	ui.build(ui.@node((Stack) { }, scroll));
	ui.flush();

	// Horizontal scroll mounts a 3rd child thumb.
	test::eq(scroll.children.len(), 3);
	Element* vthumb = scroll.children[1];
	Element* hthumb = scroll.children[2];
	test::@check(vthumb.widget_as(ScrollThumb).visible);
	test::@check(hthumb.widget_as(ScrollThumb).visible);

	// Horizontal wheel moves scroll_offset_x.
	ui.wheel({ 50, 50 }, 0.0, dx: -1.0);
	test::eq_approx(sw.scroll_offset_x, 40.0, 3);

	// Shift + vertical wheel scrolls horizontally too.
	ui.wheel({ 50, 50 }, -1.0, held: { Key.LEFT_SHIFT });
	test::eq_approx(sw.scroll_offset_x, 80.0, 3);

	// Drag vertical thumb down to the bottom.
	Vec2 vstart = vthumb.absolute + vthumb.size * 0.5f;
	ui.drag(vstart, { vstart.x, 95.0 });
	test::@check(sw.scroll_offset > 200.0f);

	// Drag horizontal thumb right.
	float before_x = sw.scroll_offset_x;
	Vec2 hstart = hthumb.absolute + hthumb.size * 0.5f;
	ui.drag(hstart, { hstart.x + 30.0f, hstart.y });
	test::@check(sw.scroll_offset_x > before_x);
}

fn void scroll_into_view_reveals_offscreen_target() @test
{
	Ui* ui = cui::new_ui({ 200.0, 200.0 });
	defer ui.free();

	Element* top = ui.@node((Rectangle) { .size = { 80, 40 } });
	Element* pad = ui.@node((Rectangle) { .size = { 80, 200 } });
	Element* bot = ui.@node((Rectangle) { .size = { 80, 40 } });
	Element* scroll = ui.@node((Scroll) { .size = { 100, 100 } }, ui.@node((Column) { }, top, pad, bot));
	Scroll* sw = scroll.widget_as(Scroll);
	ui.build(ui.@node((Stack) { }, scroll));
	ui.flush();

	sw.scroll_into_view(scroll, bot);
	ui.flush();
	test::@check(bot.absolute.y + bot.size.y <= scroll.size.y);

	sw.scroll_into_view(scroll, top);
	ui.flush();
	test::eq_approx(sw.scroll_offset, 0.0, 3);
}
