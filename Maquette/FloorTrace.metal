#include <metal_stdlib>
using namespace metal;

// Encode into the scene's own drawable, not a separately composited UI layer.
// Two floor digits, a space, then four submission digits.
struct TracePoint {
    float4 position [[position]];
    float2 cell;
};

vertex TracePoint maquetteTraceVertex(uint id [[vertex_id]], constant float2 &viewport [[buffer(0)]]) {
    float2 uv = float2(id & 1, id >> 1);
    float2 extent = float2(29, 7) * clamp(viewport.x / 340.f, 3.f, 9.f);
    float2 xy = float2(0.96f, 0.64f) + float2(uv.x - 1, -uv.y) * 2 * extent / viewport;
    return { float4(xy, 1, 1), uv * float2(29, 7) };
}

// 3x5 bitmap font, most significant bit at top left.
constant ushort glyphs[] = {
    0b111101101101111, 0b010110010010111, 0b111001111100111, 0b111001111001111,
    0b101101111001001, 0b111100111001111, 0b111100111101111, 0b111001001001001,
    0b111101111101111, 0b111101111001111
};

fragment half4 maquetteTraceFragment(TracePoint in [[stage_in]], constant uint2 &digits [[buffer(0)]]) {
    int2 p = int2(in.cell) - 1;
    int slot = p.x / 4;
    half4 background = half4(0.01h, 0.01h, 0.01h, 1);
    if (p.x < 0 || p.x >= 27 || p.y < 0 || p.y > 4 || p.x % 4 == 3 || slot == 2) return background;
    uint places[] = {10, 1, 1, 1000, 100, 10, 1};
    uint digit = (slot < 2 ? digits.x : digits.y) / places[slot] % 10;
    if (!(glyphs[digit] & (1 << (14 - 3 * p.y - p.x % 4)))) return background;
    return slot < 2 ? half4(0, 1, 1, 1) : half4(1);
}
