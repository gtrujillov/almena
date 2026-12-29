/// Compiled by the GPU driver the first time, so the app does not need a separate file for it.
enum TourShaders {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct Frame {
        float4 clock;    // time, step, aspect, height in pixels
        float4 pointer;  // position, strength, seconds since the shape changed
        float4 shock;    // origin, age, power
        float4 tint;     // color of the wall, brightness limit
        float4 mood;     // color of the news, how much of it
        float4 light;    // position, strength, dawn
        float4 view;     // size of the shape and height of its center
    };
    struct Grain { float4 place; float4 speed; };   // position and seed; velocity and warmth

    static float hash(float2 p) { p = fract(p * float2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
    static float noise(float2 p) {
        float2 i = floor(p), f = fract(p);
        f = f * f * (3 - 2 * f);
        return mix(mix(hash(i), hash(i + float2(1, 0)), f.x), mix(hash(i + float2(0, 1)), hash(i + float2(1, 1)), f.x), f.y);
    }
    static float clouds(float2 p) {
        float sum = 0, size = 0.5;
        for (int i = 0; i < 4; i++) { sum += size * noise(p); p = p * 2.03 + 17.1; size *= 0.5; }
        return sum;
    }

    // Every grain is pulled by its place in the shape, and pushed by the pointer and by the shocks.
    kernel void move(device Grain *grains [[buffer(0)]], constant float4 *goals [[buffer(1)]],
                     constant Frame &frame [[buffer(2)]], uint id [[thread_position_in_grid]]) {
        Grain grain = grains[id];
        float4 goal = goals[id];
        float3 place = grain.place.xyz, speed = grain.speed.xyz;
        float seed = grain.place.w, time = frame.clock.x, step = frame.clock.y;
        float2 field = float2(noise(place.xy * 1.7 + time * 0.13 + seed), noise(place.yx * 1.7 - time * 0.11 + seed * 7)) - 0.5;
        if (goal.w > 1.5) {
            // Dust: it only floats, and comes back on the other side.
            speed.xy += (field * 0.35 - speed.xy * 0.9) * step;
            speed.z -= speed.z * 0.9 * step;
            float wide = frame.clock.z * 1.25;
            if (abs(place.x) > wide) place.x = -sign(place.x) * wide * 0.99;
            if (abs(place.y) > 1.25) place.y = -sign(place.y) * 1.24;
        } else {
            float awake = smoothstep(seed * 0.55, seed * 0.55 + 0.5, frame.pointer.w);
            float3 way = goal.xyz + float3(field * 0.006, 0) - place;
            speed += way * mix(1.5, 34.0, awake) * step;
            speed.xy += float2(-way.y, way.x) * 7.0 * awake * step;
            speed *= exp(-mix(2.0, 7.4, awake) * step);
        }
        float2 away = place.xy - frame.pointer.xy;
        speed.xy += normalize(away + 1e-4) * frame.pointer.z * exp(-dot(away, away) * 42) * step;
        float2 out = place.xy - frame.shock.xy;
        float reach = length(out), front = frame.shock.z * 2.6;
        float hit = exp(-pow((reach - front) * 9, 2)) * frame.shock.w * exp(-frame.shock.z * 1.6);
        speed.xy += out / max(reach, 0.02) * hit * (0.4 + seed) * step;
        speed.z += (seed - 0.5) * hit * step;
        grain.place.xyz = place + speed * step;
        float warmth = goal.w > 0.5 && goal.w < 1.5 ? 1.0 : 0.0;
        grain.speed = float4(speed, mix(grain.speed.w, warmth, 1 - exp(-6 * step)));
        grains[id] = grain;
    }

    struct Spark { float4 position [[position]]; float size [[point_size]]; float4 color; };

    static float2 project(float3 place, constant Frame &frame, thread float &depth) {
        // The scene turns a little towards the pointer.
        float yaw = frame.pointer.x * 0.13, pitch = -frame.pointer.y * 0.09;
        float3 p = place;
        p = float3(p.x * cos(yaw) + p.z * sin(yaw), p.y, p.z * cos(yaw) - p.x * sin(yaw));
        p = float3(p.x, p.y * cos(pitch) - p.z * sin(pitch), p.z * cos(pitch) + p.y * sin(pitch));
        depth = 1 / max(0.25, 1 - p.z * 0.55);
        return p.xy * depth;
    }

    vertex Spark spark(constant Grain *grains [[buffer(0)]], constant float4 *goals [[buffer(1)]],
                       constant Frame &frame [[buffer(2)]], uint id [[vertex_id]]) {
        Grain grain = grains[id];
        float depth, seed = grain.place.w, warmth = grain.speed.w;
        float2 place = project(grain.place.xyz, frame, depth);
        bool dust = goals[id].w > 1.5;
        // Narrow windows see the same shape, smaller.
        float2 center = float2(0, frame.view.y);
        if (!dust) place = center + (place - center) * frame.view.x;
        float pace = min(1.0, length(grain.speed.xyz) * 0.5);
        float twinkle = 0.72 + 0.28 * sin(frame.clock.x * (1 + seed * 3) + seed * 90);
        float3 calm = mix(frame.tint.rgb, frame.mood.rgb, frame.mood.w);
        float3 color = calm * (0.16 + 0.30 * seed * seed + 0.55 * pace);
        float3 amber = float3(1.0, 0.36, 0.035) * mix(0.10, 0.34 * frame.tint.w, frame.light.z);
        color = mix(color, amber, warmth) * twinkle;
        if (dust) color = mix(calm, float3(1), 0.25) * (0.05 + 0.24 * pow(seed, 5)) * twinkle;
        color *= 1 - frame.light.w * 0.35;
        Spark result;
        result.position = float4(place.x / frame.clock.z, place.y, 0.5, 1);
        result.size = max(1.5, frame.clock.w / 760 * (1.5 + 2.2 * seed * seed + (dust ? 2.4 * pow(seed, 8) : 0)) * depth * (1 + warmth * 0.35));
        result.color = float4(color, 1);
        return result;
    }
    fragment float4 glow(Spark in [[stage_in]], float2 at [[point_coord]]) {
        float2 p = at * 2 - 1;
        float r = dot(p, p);
        return float4(in.color.rgb * exp(-r * 3.2) * smoothstep(1.0, 0.75, r), 0);
    }

    struct Sky { float4 position [[position]]; float2 place; };
    vertex Sky sky(uint id [[vertex_id]]) {
        float2 corner = float2(id == 1 ? 3 : -1, id == 2 ? 3 : -1);
        return { float4(corner, 0.9, 1), corner };
    }
    fragment float4 night(Sky in [[stage_in]], constant Frame &frame [[buffer(2)]]) {
        float2 p = float2(in.place.x * frame.clock.z, in.place.y);
        float time = frame.clock.x, dawn = frame.light.w;
        float2 center = float2(0, frame.view.y), q = center + (p - center) / frame.view.x;
        float3 color = mix(float3(0.0016, 0.0024, 0.0052), float3(0.0052, 0.0085, 0.0190), smoothstep(1.2, -1.1, in.place.y));
        float mist = clouds(p * 1.25 + float2(time * 0.018, -time * 0.010) + clouds(p * 0.8 - time * 0.012));
        float3 calm = mix(frame.tint.rgb, frame.mood.rgb, frame.mood.w);
        color += calm * pow(mist, 3) * 0.052;
        // The light of the wall reaches the mist around it.
        float2 lamp = q - frame.light.xy;
        float far = length(lamp * float2(0.8, 1.0));
        color += float3(1.0, 0.40, 0.08) * frame.light.z * (0.16 * exp(-far * 3.4) + 0.035 * exp(-far * 1.1)) * (0.45 + mist);
        // Dawn, from the horizon.
        float low = in.place.y + 0.25 * mist;
        float3 morning = mix(float3(0.95, 0.36, 0.10), float3(0.10, 0.17, 0.42), smoothstep(-1.1, 0.5, low));
        color += morning * dawn * (0.05 + 0.55 * exp(-(low + 1.05) * 2.1));
        // A shock leaves a ring of light.
        float ring = length(q - frame.shock.xy) - frame.shock.z * 2.6;
        color += calm * frame.shock.w * 0.0065 * exp(-ring * ring * 170) * exp(-frame.shock.z * 2.4);
        color *= 1 - 0.42 * dot(in.place, in.place) * 0.5;
        // Without this grain, dark gradients show bands.
        color += (hash(in.position.xy + fract(time) * 61) - 0.5) * 0.0011;
        return float4(max(color, 0), 1);
    }
    """
}
