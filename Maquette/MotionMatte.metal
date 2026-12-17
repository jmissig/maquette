#include <metal_stdlib>
using namespace metal;

namespace Matte {
struct Vertex {
    float3 position [[attribute(0)]];
    float3 normal [[attribute(1)]];
    float2 uv0 [[attribute(3)]];
    float2 uv1 [[attribute(4)]];
    float4 color [[attribute(5)]];
};
struct Raster {
    float4 position [[position]];
    float2 uv;
    half4 color;
    half3 normal;
    uint material [[flat]];
};
struct Transform { float4x4 world; float3x3 normal; uint material; };
struct Surface { float4 factor; float3x3 uv; float4 options; float4 emission; };
struct Material { Surface surface; texture2d<half> albedo; sampler filtering; };
}

using namespace Matte;
vertex Raster maquetteMatteVertex(Vertex in [[stage_in]], uint id [[instance_id]],
                               device const Transform *transforms [[buffer(1)]],
                               constant float4x4 &projection [[buffer(2)]],
                               constant Material *materials [[buffer(3)]]) {
    Raster v;
    v.material = transforms[id].material;
    constant Surface &surface = materials[v.material].surface;
    v.position = projection * (transforms[id].world * float4(in.position, 1));
    float3 n = transforms[id].normal * in.normal;
    v.normal = half3(n * rsqrt(max(dot(n, n), 1e-20f)));
    v.uv = (surface.uv * float3(surface.options.y == 0 ? in.uv0 : in.uv1, 1)).xy;
    v.color = half4(in.color * surface.factor);
    return v;
}

fragment half4 maquetteMatteFragment(Raster in [[stage_in]], bool front [[front_facing]],
                                    constant Material *materials [[buffer(3)]],
                                    constant float4 &sun [[buffer(4)]],
                                    constant float4 &radiance [[buffer(5)]]) {
    constant Material &material = materials[in.material];
    constant Surface &surface = material.surface;
    half4 base = in.color;
    if (surface.options.z > 0) base *= material.albedo.sample(material.filtering, in.uv);
    float coverage = 1;
    if (surface.options.x >= 0) {
        float a = base.a;
        coverage = saturate((a - surface.options.x) / max(fwidth(a), 1e-4f) + 0.5f);
        if (coverage <= 0) discard_fragment();
    }
    half3 n = (front ? in.normal : -in.normal) * rsqrt(max(dot(in.normal, in.normal), 0.0001h));
    // Approximate the daylight environment with a warm ground and cool sky.
    // Direct diffuse uses (1 - 0.04) / pi for a dielectric.
    half3 fill = mix(half3(0.31h, 0.26h, 0.21h), half3(0.73h, 0.79h, 0.91h), n.y * 0.5h + 0.5h);
    half3 direct = saturate(dot(n, half3(sun.xyz))) * half3(radiance.xyz) * 0.3056h;
    half3 c = (base.rgb * (direct + fill * half(sun.w)) + 0.018h + half3(surface.emission.xyz)) * half(radiance.w);
    // PBR Neutral: compress highlights and roll off saturation near white.
    half x = min(c.r, min(c.g, c.b));
    c -= x < 0.08h ? x - 6.25h * x * x : 0.04h;
    half peak = max(c.r, max(c.g, c.b));
    if (peak > 0.76h) {
        half mapped = 1.0h - 0.0576h / (peak - 0.52h);
        c = mix(half3(mapped), c * (mapped / peak), 1.0h / (1.0h + 0.15h * (peak - mapped)));
    }
    return half4(c, half(coverage));
}
