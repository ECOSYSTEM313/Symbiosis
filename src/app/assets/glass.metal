// Paints the shapes of shapes.zig. Every pixel is worked out as screen.zig does it, in
// whole numbers where that does so too, so that both pictures are the same.
#include <metal_stdlib>
#pragma METAL fp math_mode(safe)
#pragma METAL fp contract(off)
using namespace metal;

struct Shape {
    ushort4 area;
    uint kind, color, other, mask;
    int2 from;
    uint wide;
    float alpha;
    float v[5];
    uint angles;
};
struct Spot {
    float4 at [[position]];
    uint shape [[flat]];
};

vertex Spot corner(uint k [[vertex_id]], uint i [[instance_id]], const device Shape *shapes [[buffer(0)]], constant float2 &size [[buffer(1)]]) {
    const ushort4 a = shapes[i].area;
    const float2 p = float2(k & 1 ? a.z : a.x, k & 2 ? a.w : a.y);
    return { float4(p.x / size.x * 2 - 1, 1 - p.y / size.y * 2, 0, 1), i };
}
static uint over(uint under, uint color, uint a) {
    const uint b = 256 - a;
    const uint rb = ((color & 0xff00ff) * a + (under & 0xff00ff) * b) >> 8 & 0xff00ff;
    const uint g = ((color & 0xff00) * a + (under & 0xff00) * b) >> 8 & 0xff00;
    return rb | g;
}
static float away(float2 p, float2 q) {
    const float2 d = p - q;
    return sqrt(d.x * d.x + d.y * d.y);
}
// Reading what is there already makes the shapes wait for each other, in their order.
fragment float4 paint(Spot in [[stage_in]], float4 there [[color(0)]], const device Shape *shapes [[buffer(0)]], const device uchar *masks [[buffer(1)]]) {
    const device Shape &s = shapes[in.shape];
    const uint3 old = uint3(round(there.rgb * 255));
    uint px = old.r << 16 | old.g << 8 | old.b;
    const int2 at = int2(in.at.xy);
    const float2 p = float2(at) + 0.5;
    switch (s.kind) {
    case 0:
        px = s.color;
        break;
    case 1:
        px = over(px, s.color, s.other);
        break;
    case 2: {
        const int2 m = at - s.from;
        const uint a = masks[s.mask + uint(m.y) * s.wide + uint(m.x)];
        px = over(px, s.color, a + (a >> 7));
        break;
    }
    case 3: {
        const float a = clamp(s.v[2] + 0.5f - away(p, float2(s.v[0], s.v[1])), 0.0f, 1.0f) * s.alpha;
        px = over(px, s.color, uint(a * 256));
        break;
    }
    case 4: {
        const float dx = p.x - s.v[0], dy = p.y - s.v[1], r = s.v[2];
        const float k = 1 - (dx * dx + dy * dy) / (r * r);
        if (k > 0) {
            const uint a = uint(k * k * k * s.alpha * 256);
            uint sum = 0;
            for (uint n = 0; n < 24; n += 8) sum |= min(255u, (px >> n & 255) + ((s.color >> n & 255) * a >> 8)) << n;
            px = sum;
        }
        break;
    }
    case 5: {
        const float2 a = float2(s.v[0], s.v[1]);
        const float dx = s.v[2] - s.v[0], dy = s.v[3] - s.v[1];
        const float len = max(0.001f, dx * dx + dy * dy);
        const float along = ((p.x - a.x) * dx + (p.y - a.y) * dy) / len;
        if (s.other != 0 || (along >= 0 && along < 1)) {
            const float t = clamp(along, 0.0f, 1.0f);
            const float c = clamp(s.v[4] / 2 + 0.5f - away(p, float2(a.x + t * dx, a.y + t * dy)), 0.0f, 1.0f) * s.alpha;
            px = over(px, s.color, uint(c * 256));
        }
        break;
    }
    case 7: {
        const uint q = uint(at.x - s.from.x) * (s.wide - 1) * 256 / max(1u, s.other - 1);
        const uint i = q >> 8, f = q & 255;
        const uint v = (masks[s.mask + i] * (256 - f) + masks[s.mask + min(i + 1, s.wide - 1)] * f) >> 8;
        const uint warmth[5] = { 0x060d0b, 0x07402c, 0x0d9660, 0x5df5a4, 0xf6ffec };
        px = over(warmth[v / 64], warmth[v / 64 + 1], v % 64 * 4);
        break;
    }
    default: {
        const int2 m = at - s.from;
        const uint i = uint(m.y) * s.wide + uint(m.x);
        const uint a = masks[s.mask + i];
        const float deg = as_type<short>(ushort(masks[s.angles + 2 * i] | masks[s.angles + 2 * i + 1] << 8));
        px = over(px, deg >= s.v[0] && deg <= s.v[1] && s.v[1] - s.v[0] > 4 ? s.color : s.other, a + (a >> 7));
        break;
    }
    }
    return float4(float3(px >> 16 & 255, px >> 8 & 255, px & 255) / 255, 1);
}
