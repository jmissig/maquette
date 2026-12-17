#include <metal_stdlib>
using namespace metal;

// Copy the completed, already biased depth into SceneSprockets' current
// submission slot. No filtering, color writes, geometry or second depth bias.
vertex float4 maquetteShadowTriangle(uint id [[vertex_id]]) {
    return float4(id == 1 ? 3 : -1, id == 2 ? 3 : -1, 0, 1);
}

struct ShadowDepth { float depth [[depth(any)]]; };

fragment ShadowDepth maquetteShadowDepth(float4 pixel [[position]],
                                         depth2d_array<float> savedDepth [[texture(0)]]) {
    return { savedDepth.read(uint2(pixel.xy), 0) };
}
