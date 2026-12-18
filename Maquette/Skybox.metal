#include <metal_stdlib>
using namespace metal;

struct SkyRay {
    float4 position [[position]];
    float3 direction;
};

vertex SkyRay maquetteSkyVertex(uint id [[vertex_id]], constant float3x3 &rays [[buffer(0)]]) {
    float2 xy = float2(id == 1 ? 3 : -1, id == 2 ? 3 : -1);
    return { float4(xy, 0, 1), rays * float3(xy, 1) };
}

fragment half4 maquetteSkyFragment(SkyRay in [[stage_in]], texture2d<half> panorama [[texture(0)]],
                                   constant float &offset [[buffer(0)]]) {
    constexpr sampler s(s_address::repeat, t_address::clamp_to_edge, filter::linear, mip_filter::linear);
    float3 d = normalize(in.direction);
    float bearing = dot(d.xz, d.xz) > 0 ? atan2(d.x, -d.z) : 0;
    float2 uv = float2(0.5f + bearing / (2 * M_PI_F) + offset, acos(clamp(d.y, -1.f, 1.f)) / M_PI_F);
    // Take the short way across the longitude seam when choosing the mip.
    float2 dx = dfdx(uv), dy = dfdy(uv);
    dx.x -= round(dx.x);
    dy.x -= round(dy.x);
    return half4(panorama.sample(s, uv, gradient2d(dx, dy)).rgb, 1);
}
