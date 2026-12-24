<*
 Lightweight motion primitives: easing curves, damped `Spring`, and `Tween`.
 Designed to ride CUI's `ON_DEMAND` frame loop via `Ui.request_frame()`.
*>
module cui;
import std::math;

<*
 Easing curve mapping normalized progress `t` in [0, 1] to eased progress.
*>
alias EaseFn = fn float(float t);

fn float clamp01(float t) @local => math::clamp(t, 0.0f, 1.0f);

fn float ease_linear(float t) => clamp01(t);

fn float ease_in_quad(float t)
{
	float u = clamp01(t);
	return u * u;
}

fn float ease_out_quad(float t)
{
	float u = clamp01(t);
	return 1.0f - (1.0f - u) * (1.0f - u);
}

fn float ease_in_out_quad(float t)
{
	float u = clamp01(t);
	return u < 0.5f ? 2.0f * u * u : 1.0f - (-2.0f * u + 2.0f) * (-2.0f * u + 2.0f) * 0.5f;
}

fn float ease_out_cubic(float t)
{
	float u = 1.0f - clamp01(t);
	return 1.0f - u * u * u;
}

fn float ease_in_out_cubic(float t)
{
	float u = clamp01(t);
	if (u < 0.5f) return 4.0f * u * u * u;
	float v = -2.0f * u + 2.0f;
	return 1.0f - v * v * v * 0.5f;
}

fn float ease_out_back(float t)
{
	const float C1 = 1.70158f;
	const float C3 = C1 + 1.0f;
	float u = clamp01(t) - 1.0f;
	return 1.0f + C3 * u * u * u + C1 * u * u;
}

<*
 Semi-implicit Euler damped spring, sub-stepped for stability under large `dt`.
 Zero `stiffness`, `damping`, or `epsilon` fall back to crisp UI defaults.
*>
struct Spring
{
	float value;
	float target;
	float velocity;
	float stiffness; // 0 = 260.0
	float damping; // 0 = 26.0
	float epsilon; // 0 = 0.001
}

<*
 Jumps immediately to `v` with zero velocity.

 @param v : `New value and target.`
*>
fn void Spring.snap(&self, float v)
{
	self.value = v;
	self.target = v;
	self.velocity = 0.0f;
}

<*
 Whether the spring is within `epsilon` of its target and effectively at rest.

 @return `True when settled.`
*>
fn bool Spring.settled(&self)
{
	float eps = self.epsilon > 0.0f ? self.epsilon : 0.001f;
	return math::abs(self.target - self.value) <= eps && math::abs(self.velocity) <= eps;
}

<*
 Advances the spring by `dt` seconds (clamped to 0.1s and sub-stepped at <= 1/120s).

 @param dt : `Elapsed seconds.`
 @return `True while still moving; false once settled at target.`
*>
fn bool Spring.step(&self, float dt)
{
	if (self.settled())
	{
		self.value = self.target;
		self.velocity = 0.0f;
		return false;
	}
	if (dt <= 0.0f) return true;

	float k = self.stiffness > 0.0f ? self.stiffness : 260.0f;
	float c = self.damping > 0.0f ? self.damping : 26.0f;
	float remaining = math::min(dt, 0.1f);
	const float MAX_STEP = 1.0f / 120.0f;

	while (remaining > 0.0f)
	{
		float h = math::min(remaining, MAX_STEP);
		float accel = k * (self.target - self.value) - c * self.velocity;
		self.velocity += accel * h;
		self.value += self.velocity * h;
		remaining -= h;
	}

	if (self.settled())
	{
		self.value = self.target;
		self.velocity = 0.0f;
		return false;
	}
	return true;
}

<*
 Time-based interpolation between two values using an `EaseFn`.
*>
struct Tween
{
	float from;
	float to;
	float duration;
	float elapsed;
	EaseFn ease;
	bool active;
}

<*
 Starts (or restarts) a tween from `from` to `to` over `duration` seconds.

 @param from : `Starting value.`
 @param to : `Ending value.`
 @param duration : `Length in seconds; <= 0 finishes immediately.`
 @param ease : `Easing function (defaults to ease_out_cubic).`
*>
fn void Tween.start(&self, float from, float to, float duration, EaseFn ease = &ease_out_cubic)
{
	self.from = from;
	self.to = to;
	self.duration = math::max(duration, 0.0f);
	self.elapsed = 0.0f;
	self.ease = ease ? ease : &ease_out_cubic;
	self.active = self.duration > 0.0f;
	if (!self.active) self.elapsed = self.duration;
}

<*
 Current eased value of the tween.

 @return `Interpolated value between from and to.`
*>
fn float Tween.value(&self)
{
	if (self.duration <= 0.0f) return self.to;
	float t = clamp01(self.elapsed / self.duration);
	EaseFn fn_ease = self.ease ? self.ease : &ease_out_cubic;
	float eased = fn_ease(t);
	return self.from + (self.to - self.from) * eased;
}

<*
 Advances the tween by `dt` seconds.

 @param dt : `Elapsed seconds.`
 @return `True while still active; false once completed.`
*>
fn bool Tween.step(&self, float dt)
{
	if (!self.active) return false;
	if (dt > 0.0f) self.elapsed += dt;
	if (self.elapsed >= self.duration)
	{
		self.elapsed = self.duration;
		self.active = false;
		return false;
	}
	return true;
}
