// Hardware ray-traced water reflections tuned for iPhone 15 Pro (A17 Pro / Metal Ray Queries).
// Uses Schlick Fresnel so grazing angles mirror the world while steep angles stay clear.

const MAX_REFLECT_DISTANCE: f32 = 48.0;
const BASE_REFLECTIVITY: f32 = 0.04;
const MAX_MIRROR: f32 = 0.72;
const FADE_START: f32 = 34.0;

fn material(input: MaterialInput) -> Surface {
    let lit = input.albedo * input.shaded_tint * vec4<f32>(input.lightmap, 1.0);
    // Only water traces in the material stage; solid terrain is handled once per pixel in post.wgsl.
    if !input.translucent || input.fluid != 1u || frame.has_ray_tracing == 0u {
        return Surface(lit);
    }

    let dist = length(input.position);
    let fade = 1.0 - smoothstep(FADE_START, MAX_REFLECT_DISTANCE, dist);
    if fade <= 0.001 {
        return Surface(lit);
    }

    let view_dir = normalize(input.position);
    let normal = normalize(input.normal);
    let ndotv = clamp(dot(-view_dir, normal), 0.0, 1.0);
    // Schlick Fresnel approximation for water-air boundary.
    let fresnel = BASE_REFLECTIVITY + (1.0 - BASE_REFLECTIVITY) * pow(1.0 - ndotv, 4.0);
    let mirror = clamp(fresnel * MAX_MIRROR, 0.08, MAX_MIRROR) * fade;

    let refl_dir = reflect(view_dir, normal);
    let hit = trace(input.position + normal * 0.02, refl_dir, MAX_REFLECT_DISTANCE);

    var reflected = frame.sky_color.rgb;
    if hit.distance >= 0.0 {
        // Gentle distance fog blend toward sky color so reflections sit naturally in the scene.
        let hit_fog = smoothstep(MAX_REFLECT_DISTANCE * 0.45, MAX_REFLECT_DISTANCE, hit.distance);
        let hit_color = hit.albedo.rgb * hit.shaded_tint.rgb;
        reflected = mix(hit_color, frame.sky_color.rgb, hit_fog);
    }

    let tinted = reflected * max(input.lightmap, vec3<f32>(0.08));
    return Surface(vec4<f32>(mix(lit.rgb, tinted, mirror), lit.a));
}
