#ifndef TILEBREAK_INCLUDED
#define TILEBREAK_INCLUDED

// Anti-tiling for layered terrain shaders. A layer is read through a few taps instead of one, each with its own offset
// and rotation, and the taps are blended by weights that follow the layer's height, so a stone stays a whole stone.
//
//   _TILEBREAK_HEX       three overlapping hex cells per pixel, each with its own offset and rotation (Mikkelsen,
//                        Practical Real-Time Hex-Tiling).
//   _TILEBREAK_VARIANTS  a low-frequency noise picks between eight shifted and turned copies of the tile and blends the
//                        two nearest (Quilez, Texture Repetition, technique 3).
//   _TILEBREAK_MACRO     the same layer at a larger, non-integer scale, mixed in by world noise, with a tint ramp.
//
// The keywords are declared by the shader that includes this file (shader_feature_local_fragment). This file reads no
// material property by name: it is included before the shader's constant buffer, and puts the properties it needs into
// that buffer through TILEBREAK_MATERIAL_PROPERTIES. The TILEBREAK_* macros at the end bind its functions to them.

#define TILEBREAK_PI 3.14159265358979323846
#define TILEBREAK_TWO_PI 6.28318530717958647693
#define TILEBREAK_HALF_PI 1.57079632679489661923

// Declare inside the shader's UnityPerMaterial constant buffer.
#define TILEBREAK_MATERIAL_PROPERTIES                                                                                  \
    float _TileBreakScale, _TileBreakSharpness, _TileBreakHeightContrast;                                              \
    float _MacroScale, _MacroStrength, _MacroNoiseSize;                                                                \
    half4 _MacroTintLow, _MacroTintHigh;

#if defined(_TILEBREAK_HEX)
    #define TILEBREAK_TAPS 3
#elif defined(_TILEBREAK_VARIANTS)
    #define TILEBREAK_TAPS 2
#else
    #define TILEBREAK_TAPS 1
#endif

#if defined(_TILEBREAK_HEX) || defined(_TILEBREAK_VARIANTS) || defined(_TILEBREAK_MACRO)
    #define TILEBREAK_ACTIVE
#endif

float2 TilebreakRotate(float2 v, float2 cs)
{
    return float2(cs.x * v.x - cs.y * v.y, cs.y * v.x + cs.x * v.y);
}

float2 TilebreakHash2(float2 p)
{
    float2 r = float2(dot(p, float2(127.1, 311.7)), dot(p, float2(269.5, 183.3)));
    return frac(sin(r) * 43758.5453);
}

// Three overlapping hex cells per pixel, each sampling the tile with its own offset and rotation. uv: each cell's sample
// position; cs: its rotation as (cos, sin), to turn derivatives and normals; w: base weights. Breakup 0 puts all three
// cells on the original tile, so the result is the plain texture.
void TilebreakHexCells(float2 st, float cellsPerTile, float rotation, float breakup, out float2 uv[3], out float2 cs[3], out float3 w)
{
    const float sqrt3x2 = 3.46410162;
    float2 g = st * cellsPerTile * sqrt3x2;
    float2 skewed = float2(g.x, -0.57735027 * g.x + 1.15470054 * g.y);
    float2 baseCell = floor(skewed);
    float3 f = float3(frac(skewed), 0);
    f.z = 1.0 - f.x - f.y;
    float s = step(0.0, -f.z);
    float s2 = 2.0 * s - 1.0;
    w = float3(-f.z * s2, s - f.y * s2, s - f.x * s2);
    float2 cell[3] = { baseCell + float2(s, s), baseCell + float2(s, 1.0 - s), baseCell + float2(1.0 - s, s) };

    [unroll]
    for (int k = 0; k < 3; k++)
    {
        float2 v = cell[k];
        float angle = abs(v.x * v.y) + abs(v.x + v.y) + TILEBREAK_PI;
        angle = fmod(angle, TILEBREAK_TWO_PI);
        angle = angle > TILEBREAK_PI ? angle - TILEBREAK_TWO_PI : angle;
        angle *= rotation * breakup;
        cs[k] = float2(cos(angle), sin(angle));
        float2 centre = float2(v.x + 0.5 * v.y, 0.8660254 * v.y) / (sqrt3x2 * cellsPerTile);
        uv[k] = TilebreakRotate(st - centre, cs[k]) + centre + TilebreakHash2(v) * breakup;
    }
}

// Smooth value noise for the variants and the macro blend.
float TilebreakGroundHash(float2 p)
{
    p = frac(p * float2(233.34, 851.73));
    p += dot(p, p + 23.45);
    return frac(p.x * p.y);
}

float TilebreakGroundNoise(float2 p)
{
    float2 i = floor(p);
    float2 f = frac(p);
    f = f * f * (3.0 - 2.0 * f);
    return lerp(lerp(TilebreakGroundHash(i), TilebreakGroundHash(i + float2(1, 0)), f.x),
                lerp(TilebreakGroundHash(i + float2(0, 1)), TilebreakGroundHash(i + float2(1, 1)), f.x), f.y);
}

struct TilebreakTaps
{
    float2 uv[3];
    float2 cs[3];   // the tap's rotation as (cos, sin)
    float w[3];     // blend weight
    float2 dx[3];
    float2 dy[3];
};

// rotation: 0 keeps the tile upright, 1 turns it freely. breakup: 0 leaves the tile exactly as authored (all taps on it).
// scale: hex cells per tile, or the variant noise's frequency.
TilebreakTaps TilebreakMakeTaps(float2 st, float rotation, float breakup, float scale)
{
    TilebreakTaps t = (TilebreakTaps)0;
    float2 dx = ddx(st);
    float2 dy = ddy(st);

#if defined(_TILEBREAK_HEX)
    float2 uv[3];
    float2 cs[3];
    float3 w;
    TilebreakHexCells(st, scale, rotation, breakup, uv, cs, w);
    [unroll]
    for (int k = 0; k < 3; k++)
    {
        t.uv[k] = uv[k];
        t.cs[k] = cs[k];
        t.w[k] = w[k];
        t.dx[k] = TilebreakRotate(dx, cs[k]);
        t.dy[k] = TilebreakRotate(dy, cs[k]);
    }
#elif defined(_TILEBREAK_VARIANTS)
    float index = TilebreakGroundNoise(st * scale * 0.35) * 8.0;
    float i = floor(index);
    float b = smoothstep(0.25, 0.75, index - i);

    [unroll]
    for (int k = 0; k < 2; k++)
    {
        float variant = i + k;
        float2 offset = TilebreakHash2(float2(variant, variant * 1.7 + 3.1)) * breakup;
        float angle = floor(frac(variant * 0.618034) * 4.0) * TILEBREAK_HALF_PI * rotation * breakup;
        float2 cs = float2(cos(angle), sin(angle));
        t.uv[k] = TilebreakRotate(st, cs) + offset;
        t.cs[k] = cs;
        t.w[k] = k == 0 ? 1.0 - b : b;
        t.dx[k] = TilebreakRotate(dx, cs);
        t.dy[k] = TilebreakRotate(dy, cs);
    }
#else
    t.uv[0] = st;
    t.cs[0] = float2(1, 0);
    t.w[0] = 1.0;
    t.dx[0] = dx;
    t.dy[0] = dy;
#endif
    return t;
}

// Moves every tap by a shift in the layer's texture space, turned into each tap's own frame.
void TilebreakShiftTaps(inout TilebreakTaps t, float2 shift)
{
    [unroll]
    for (int k = 0; k < TILEBREAK_TAPS; k++)
        t.uv[k] += TilebreakRotate(shift, t.cs[k]);
}

// A pixel's final tap weights, by height blending: each tap scores its height (scaled by the height contrast) plus its
// cell weight, and only taps within a thin band of the best score contribute. A stone shows where its own cell is about
// the leading one and the switch to the dirt beside it is sharp, so it neither fades through the dirt nor turns up from
// a cell that barely reaches the pixel. A higher sharpness makes the band thinner.
float3 TilebreakTapWeights(TilebreakTaps t, float3 heights, float sharpness, float heightContrast)
{
    if (TILEBREAK_TAPS == 1) return float3(1.0, 0.0, 0.0);
    float3 w = float3(t.w[0], t.w[1], TILEBREAK_TAPS > 2 ? t.w[2] : 0.0);
    w /= max(w.x + w.y + w.z, 1e-5);
    float3 score = heights * heightContrast + w;
    if (TILEBREAK_TAPS < 3) score.z = -1e4;
    float best = max(max(score.x, score.y), score.z);
    float band = 0.4 / max(sharpness, 0.5);
    float3 share = max(score - best + band, 0.0);
    return share / max(share.x + share.y + share.z, 1e-5);
}

float2 TilebreakMacroUV(float2 st, float macroScale)
{
    return TilebreakRotate(st * macroScale, float2(0.8, 0.6)) + 0.37;
}

// Mixes the macro sample into the albedo by world noise and tints it. xz: world position in metres.
void TilebreakApplyMacro(inout half4 albedo, half4 macro, float2 xz, float noiseSize, float strength, half3 tintLow, half3 tintHigh)
{
#if defined(_TILEBREAK_MACRO)
    float n = TilebreakGroundNoise(xz / max(noiseSize, 0.1)) * 0.65 + TilebreakGroundNoise(xz / max(noiseSize, 0.1) * 2.3 + 11.7) * 0.35;
    half mixAmount = smoothstep(0.3, 0.7, n) * strength;
    albedo.rgb = lerp(albedo.rgb, macro.rgb, mixAmount);
    float tintNoise = TilebreakGroundNoise(xz / max(noiseSize * 1.7, 0.1) + 5.3);
    albedo.rgb *= lerp(tintLow, tintHigh, smoothstep(0.2, 0.8, tintNoise));
#endif
}

// The functions above bound to the material properties of TILEBREAK_MATERIAL_PROPERTIES. They expand where the shader's
// constant buffer is already declared.
#define TILEBREAK_MAKE_TAPS(st, rotation, breakup) TilebreakMakeTaps(st, rotation, breakup, _TileBreakScale)
#define TILEBREAK_TAP_WEIGHTS(t, heights) TilebreakTapWeights(t, heights, _TileBreakSharpness, _TileBreakHeightContrast)
#define TILEBREAK_MACRO_UV(st) TilebreakMacroUV(st, _MacroScale)
#define TILEBREAK_APPLY_MACRO(albedo, macro, xz) \
    TilebreakApplyMacro(albedo, macro, xz, _MacroNoiseSize, _MacroStrength, _MacroTintLow.rgb, _MacroTintHigh.rgb)

// A tap of a texture, with the tap's own derivatives so the mip stays right under its rotation.
#define TILEBREAK_SAMPLE(tex, samp, t, k) SAMPLE_TEXTURE2D_GRAD(tex, samp, (t).uv[k], (t).dx[k], (t).dy[k])

#endif
