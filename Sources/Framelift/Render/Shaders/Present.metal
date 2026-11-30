// SPDX-License-Identifier: AGPL-3.0-only
// Bi-planar 4:2:0 (8/10-bit) -> gamma-encoded R'G'B' for the CAMetalLayer drawable; matrix and range
// come from the stream's tags (ColourPipeline.swift). Letterboxing is done with the viewport.
#include <metal_stdlib>
using namespace metal;

struct PresentVertexOut {
    float4 position [[position]];
    float2 uv;
};

// ColourMapping.constants (PresentColourConstants in Swift): 5 x float4.
struct PresentColour {
    float4 r;        // xyz: weights of (Y', Cb', Cr') for R
    float4 g;
    float4 b;
    float4 range;    // Y' = y * x + y, C' = c * z + w (y, c: unorm samples)
    float4 params;   // x: sharpening; yz: chroma offset (uv); w: source pixels per output pixel
};

static inline float3 present_yuv_to_rgb(float luma, float2 chroma, constant PresentColour &k)
{
    const float3 v = float3(luma * k.range.x + k.range.y, chroma * k.range.z + k.range.w);
    return saturate(float3(dot(k.r.xyz, v), dot(k.g.xyz, v), dot(k.b.xyz, v)));
}

// One oversized triangle covering the viewport; no vertex buffer.
vertex PresentVertexOut present_vertex(uint vid [[vertex_id]])
{
    const float2 p = float2(float((vid << 1) & 2), float(vid & 2));
    PresentVertexOut out;
    out.position = float4(p * 2.0 - 1.0, 0.0, 1.0);
    out.uv = float2(p.x, 1.0 - p.y);
    return out;
}

fragment float4 present_fragment(PresentVertexOut in [[stage_in]],
                                 texture2d<float> lumaTexture [[texture(0)]],
                                 texture2d<float> chromaTexture [[texture(1)]],
                                 constant PresentColour &colour [[buffer(0)]])
{
    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    return float4(present_yuv_to_rgb(lumaTexture.sample(s, in.uv).r, chromaTexture.sample(s, in.uv + colour.params.yz).rg, colour), 1.0);
}

// Lanczos-2 weighting and paired taps adapted from Veyra f5c56a5 (GPL-3.0-only),
// shaders/Lanczos2AA.hlsli and shaders/PresentBlit.hlsl.
static inline float4 present_lanczos_weights(float4 x)
{
    const float4 u = x * x;
    const float4 edge = 1 - u * 0.25;
    const float4 poly = ((((-0.00009722712 * u + 0.002066204) * u - 0.02167649) * u
                         + 0.14157045) * u - 0.55597864) * u + 0.99999049;
    return select(float4(0), (1 - u) * edge * edge * poly, u < 4);
}

// Pair taps within each lobe so the hardware's bilinear sampler evaluates both at once.
static inline void present_minify_axis(float p, float scale, thread float4 &position, thread float4 &weight)
{
    const float first = floor(p - scale) + 1.0;
    const float count = ceil(p + scale) - first;
    const float4 start = float4(first - 2.0, first, first + 2.0, first + count);
    const float4 a = present_lanczos_weights((start - p) / scale) * float4(1, 1, count >= 3, 1);
    const float4 b = present_lanczos_weights((start + 1.0 - p) / scale) * float4(1, count >= 2, count >= 4, 1);
    weight = a + b;
    position = start + b / select(float4(1), weight, abs(weight) > 0.00001);
    weight /= dot(weight, float4(1));
}

fragment float4 present_downscale_fragment(PresentVertexOut in [[stage_in]],
                                           texture2d<float> lumaTexture [[texture(0)]],
                                           texture2d<float> chromaTexture [[texture(1)]],
                                           constant PresentColour &colour [[buffer(0)]])
{
    constexpr sampler sampler2D(coord::normalized, address::clamp_to_edge, filter::linear);
    const float2 size = float2(lumaTexture.get_width(), lumaTexture.get_height());
    const float2 p = in.uv * size - 0.5;
    const float scale = clamp(colour.params.w, 1.0, 2.0);
    float4 x, y, wx, wy;
    present_minify_axis(p.x, scale, x, wx);
    present_minify_axis(p.y, scale, y, wy);
    float luma = 0;
    for (uint j = 0; j < 4; ++j) {
        for (uint i = 0; i < 4; ++i) {
            const float2 uv = (float2(x[i], y[j]) + 0.5) / size;
            luma += wx[i] * wy[j] * lumaTexture.sample(sampler2D, uv).r;
        }
    }
    const float2 chroma = chromaTexture.sample(sampler2D, in.uv + colour.params.yz).rg;
    return float4(present_yuv_to_rgb(luma, chroma, colour), 1.0);
}

// Catmull-Rom weights for the taps at -1, 0, +1, +2 around fraction f (sum 1). Polynomial, since a
// Lanczos window needs sin() per tap.
static inline float4 present_catmull_rom_weights(float f)
{
    const float f2 = f * f, f3 = f2 * f;
    return float4(-0.5 * f3 + f2 - 0.5 * f,
                  1.5 * f3 - 2.5 * f2 + 1.0,
                  -1.5 * f3 + 2.0 * f2 + 0.5 * f,
                  0.5 * f3 - 0.5 * f2);
}

static inline float4 present_bspline_weights(float f)
{
    const float f2 = f * f, f3 = f2 * f, g = 1.0 - f;
    return float4(g * g * g, 3.0 * f3 - 6.0 * f2 + 4.0, -3.0 * f3 + 3.0 * f2 + 3.0 * f + 1.0, f3) / 6.0;
}

// Upscaler: Catmull-Rom luma held to the nearest 2x2 texels, plus an unsharp mask against a B-spline
// blur held to the 4x4 range. Chroma is bilinear, at its sited position.
fragment float4 present_sharp_fragment(PresentVertexOut in [[stage_in]],
                                       texture2d<float> lumaTexture [[texture(0)]],
                                       texture2d<float> chromaTexture [[texture(1)]],
                                       constant PresentColour &colour [[buffer(0)]])
{
    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    const float2 size = float2(lumaTexture.get_width(), lumaTexture.get_height());
    const float2 p = in.uv * size - 0.5;
    const float2 base = floor(p);
    const float2 f = p - base;
    // Gathers around the texel corner base+1 cover texels base-1 .. base+2 on both axes.
    // gather(): w = (x0,y0), z = (x1,y0), x = (x0,y1), y = (x1,y1).
    const float2 c = (base + 1.0) / size;
    const float4 tl = lumaTexture.gather(s, c, int2(-1, -1));
    const float4 tr = lumaTexture.gather(s, c, int2( 1, -1));
    const float4 bl = lumaTexture.gather(s, c, int2(-1,  1));
    const float4 br = lumaTexture.gather(s, c, int2( 1,  1));
    const float4 r0 = float4(tl.w, tl.z, tr.w, tr.z);
    const float4 r1 = float4(tl.x, tl.y, tr.x, tr.y);
    const float4 r2 = float4(bl.w, bl.z, br.w, br.z);
    const float4 r3 = float4(bl.x, bl.y, br.x, br.y);
    const float4 wx = present_catmull_rom_weights(f.x);
    const float4 wy = present_catmull_rom_weights(f.y);
    const float lz = wy.x * dot(r0, wx) + wy.y * dot(r1, wx) + wy.z * dot(r2, wx) + wy.w * dot(r3, wx);

    const float a = r1.y, b = r1.z, cc = r2.y, d = r2.z;
    const float mn = min(min(a, b), min(cc, d));
    const float mx = max(max(a, b), max(cc, d));
    const float held = clamp(lz, mn, mx);

    const float4 bx = present_bspline_weights(f.x);
    const float4 by = present_bspline_weights(f.y);
    const float blur = by.x * dot(r0, bx) + by.y * dot(r1, bx) + by.z * dot(r2, bx) + by.w * dot(r3, bx);
    const float4 lo = min(min(r0, r1), min(r2, r3)), hi = max(max(r0, r1), max(r2, r3));
    const float mn4 = min(min(lo.x, lo.y), min(lo.z, lo.w));
    const float mx4 = max(max(hi.x, hi.y), max(hi.z, hi.w));
    // CAS amplitude: 1 in flat or mid-contrast areas, falling to 0 near clipping / hard edges.
    const float amp = sqrt(saturate(min(mn4, 1.0 - mx4) / max(mx4, 1e-4)));
    const float luma = clamp(held + colour.params.x * amp * (held - blur), mn4, mx4);

    return float4(present_yuv_to_rgb(luma, chromaTexture.sample(s, in.uv + colour.params.yz).rg, colour), 1.0);
}

// MetalFX path: the scaler's RGB output, drawn 1:1 into the letterboxed viewport.
fragment float4 copy_fragment(PresentVertexOut in [[stage_in]],
                              texture2d<float> rgb [[texture(0)]])
{
    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    return float4(rgb.sample(s, in.uv).rgb, 1.0);
}

// FPS HUD, drawn in the same pass (viewport = HUD rectangle, same full-screen triangle), so
// no extra layer sits above the CAMetalLayer. Text texture: r = glyph coverage, g = red.
fragment float4 hud_fragment(PresentVertexOut in [[stage_in]],
                             texture2d<float> text [[texture(0)]])
{
    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::nearest);
    const float2 t = text.sample(s, in.uv).rg;
    if (t.r > 0.5) {
        return float4((t.g > 0.5 ? float3(1.0, 0.3, 0.3) : float3(1.0)), 1.0);
    }
    return float4(0.0, 0.0, 0.0, 0.6);
}
