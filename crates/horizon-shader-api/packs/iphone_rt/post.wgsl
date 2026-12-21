// Soft hardware ray-traced sun shadows tuned for iPhone 15 Pro (A17 Pro / Metal Ray Queries).
// Uses a 2-tap rotated shadow check with cool sky tint and smooth distance fade to avoid popping.

const SHADOW_REACH: f32 = 160.0;
const SHADOW_BRIGHTNESS: vec3<f32> = vec3<f32>(0.46, 0.50, 0.60);
const SUN_SPREAD: f32 = 0.018;

fn hash12(p: vec2<f32>) -> f32 {
    let h = dot(p, vec2<f32>(127.1, 311.7));
    return fract(sin(h) * 43758.5453123);
}

fn post(input: PostInput) -> vec4<f32> {
    let sun = frame.sun_direction;
    let sunless = frame.dimension != 0 || sun.y <= 0.02;
    if frame.has_ray_tracing == 0u || input.depth == 0.0 || sunless {
        return input.color;
    }

    let position = view_position(input.uv, input.depth);
    let edge = max(abs(position.x), abs(position.z));
    if edge > frame.ray_distance {
        return input.color;
    }

    // Smoothly fade RT shadows out over the outer 25% of the TLAS radius.
    let fade = 1.0 - smoothstep(frame.ray_distance * 0.75, frame.ray_distance, edge);
    if fade <= 0.001 {
        return input.color;
    }

    // Lift ray origin slightly toward the camera to avoid self-intersection on block faces.
    let dist = length(position);
    let origin = position * (1.0 - 0.002 - 0.02 / max(dist, 0.02));

    // Build a cheap tangent basis around the sun direction for soft penumbra sampling.
    let ref_up = select(vec3<f32>(0.0, 1.0, 0.0), vec3<f32>(1.0, 0.0, 0.0), abs(sun.y) > 0.9);
    let tangent = normalize(cross(ref_up, sun));
    let bitangent = cross(sun, tangent);

    let angle = hash12(input.uv * 1024.0) * 6.2831853;
    let offset = (tangent * cos(angle) + bitangent * sin(angle)) * SUN_SPREAD;

    let hit_a = select(0.0, 1.0, trace_any(origin, normalize(sun + offset), SHADOW_REACH));
    let hit_b = select(0.0, 1.0, trace_any(origin, normalize(sun - offset), SHADOW_REACH));
    let occlusion = (hit_a + hit_b) * 0.5 * fade;

    // Preserve shadow color temperature (cool sky bounce) rather than flat grey darkening.
    let shadow_tint = mix(vec3<f32>(1.0), SHADOW_BRIGHTNESS, occlusion);
    let sun_fade = smoothstep(0.02, 0.18, sun.y);
    let final_tint = mix(vec3<f32>(1.0), shadow_tint, sun_fade);

    return vec4<f32>(input.color.rgb * final_tint, input.color.a);
}
