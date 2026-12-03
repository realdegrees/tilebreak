#ifndef TILEBREAK_TERRAIN_SURFACE_INCLUDED
#define TILEBREAK_TERRAIN_SURFACE_INCLUDED

// The terrain surface with its tiling broken up. Included by TilebreakTerrainLitPasses.hlsl after its own mixers, and only
// where a tile breakup keyword is on; everything else takes URP's own path untouched. Every map of a layer (albedo,
// normal, mask) reads the same per-pixel taps, and the taps' final weights follow the layer's height.

// One layer's mask taps under the final tap weights, which the colour and normal then reuse.
#define TILEBREAK_LAYER_MASK(i, t, mask)                                                                               \
    {                                                                                                                  \
        half4 m[3]; m[0] = 0.5h; m[1] = 0.5h; m[2] = 0.5h;                                                             \
        float3 tapH = 0;                                                                                               \
        [unroll] for (int k = 0; k < TILEBREAK_TAPS; k++)                                                              \
        {                                                                                                              \
            m[k] = lerp(0.5h, TILEBREAK_SAMPLE(_Mask##i, sampler_Mask0, t, k), _LayerHasMask##i);                      \
            tapH[k] = m[k].b;                                                                                          \
        }                                                                                                              \
        float3 tapW = TILEBREAK_TAP_WEIGHTS(t, tapH);                                                                  \
        mask = 0;                                                                                                      \
        [unroll] for (int k2 = 0; k2 < TILEBREAK_TAPS; k2++)                                                           \
        {                                                                                                              \
            t.w[k2] = tapW[k2];                                                                                        \
            mask += (half)tapW[k2] * m[k2];                                                                            \
        }                                                                                                              \
        mask = mask * _MaskMapRemapScale##i + _MaskMapRemapOffset##i;                                                  \
    }

#define TILEBREAK_LAYER_WEIGHTS_NOMASK(t)                                                                              \
    {                                                                                                                  \
        float3 tapW = TILEBREAK_TAP_WEIGHTS(t, float3(0.5, 0.5, 0.5));                                                 \
        [unroll] for (int k2 = 0; k2 < TILEBREAK_TAPS; k2++)                                                           \
            t.w[k2] = tapW[k2];                                                                                        \
    }

#define TILEBREAK_LAYER_ALBEDO(i, t, st, xz, albedo)                                                                   \
    {                                                                                                                  \
        albedo = 0;                                                                                                    \
        [unroll] for (int k = 0; k < TILEBREAK_TAPS; k++)                                                              \
            albedo += t.w[k] * TILEBREAK_SAMPLE(_Splat##i, sampler_Splat0, t, k);                                      \
        TILEBREAK_APPLY_MACRO(albedo, SAMPLE_TEXTURE2D(_Splat##i, sampler_Splat0, TILEBREAK_MACRO_UV(st)), xz);        \
        albedo.rgb *= _DiffuseRemapScale##i.rgb;                                                                       \
    }

#define TILEBREAK_LAYER_NORMAL(i, t, normal)                                                                           \
    {                                                                                                                  \
        normal = 0;                                                                                                    \
        [unroll] for (int k = 0; k < TILEBREAK_TAPS; k++)                                                              \
        {                                                                                                              \
            half3 n = UnpackNormalScale(TILEBREAK_SAMPLE(_Normal##i, sampler_Normal0, t, k), _NormalScale##i);         \
            n.xy = TilebreakRotate(n.xy, float2(t.cs[k].x, -t.cs[k].y));                                               \
            normal += t.w[k] * n;                                                                                      \
        }                                                                                                              \
    }

struct TilebreakTerrainInput
{
    float4 uvSplat01;
    float4 uvSplat23;
    float3 positionWS;
};

// Everything SplatmapMix and ComputeMasks produce, from the broken-up taps. The depth-normals pass calls it too, without
// colour, so the normals the screen-space effects read match the lit surface exactly.
void TilebreakTerrainSurface(TilebreakTerrainInput IN, bool withColor, inout half4 splatControl, out half4 masks[4], out half weight,
    out half4 mixedDiffuse, out half4 defaultSmoothness, inout half3 mixedNormal)
{
    float2 xz = IN.positionWS.xz;
    // A layer's breakup and cell rotation ride in its Smoothness and Metallic: the engine hands those to every splat
    // pass per layer, and a layer with a mask map takes its smoothness and metallic from the mask instead.
    TilebreakTaps t0 = TILEBREAK_MAKE_TAPS(IN.uvSplat01.xy, _Metallic0, _Smoothness0);
    TilebreakTaps t1 = TILEBREAK_MAKE_TAPS(IN.uvSplat01.zw, _Metallic1, _Smoothness1);
    TilebreakTaps t2 = TILEBREAK_MAKE_TAPS(IN.uvSplat23.xy, _Metallic2, _Smoothness2);
    TilebreakTaps t3 = TILEBREAK_MAKE_TAPS(IN.uvSplat23.zw, _Metallic3, _Smoothness3);
    mixedDiffuse = 0.0h;
    defaultSmoothness = 0.0h;

#if defined(_MASKMAP)
    TILEBREAK_LAYER_MASK(0, t0, masks[0])
    TILEBREAK_LAYER_MASK(1, t1, masks[1])
    TILEBREAK_LAYER_MASK(2, t2, masks[2])
    TILEBREAK_LAYER_MASK(3, t3, masks[3])
#else
    TILEBREAK_LAYER_WEIGHTS_NOMASK(t0)
    TILEBREAK_LAYER_WEIGHTS_NOMASK(t1)
    TILEBREAK_LAYER_WEIGHTS_NOMASK(t2)
    TILEBREAK_LAYER_WEIGHTS_NOMASK(t3)
    masks[0] = 0.5h * _MaskMapRemapScale0 + _MaskMapRemapOffset0;
    masks[1] = 0.5h * _MaskMapRemapScale1 + _MaskMapRemapOffset1;
    masks[2] = 0.5h * _MaskMapRemapScale2 + _MaskMapRemapOffset2;
    masks[3] = 0.5h * _MaskMapRemapScale3 + _MaskMapRemapOffset3;
#endif

#ifdef _TERRAIN_BLEND_HEIGHT
    {
        half passWeight = dot(splatControl, 1.0h);
        if (passWeight > 0.0h)
        {
            half4 normalized = splatControl / passWeight;
            HeightBasedSplatModify(normalized, masks);
            splatControl = normalized * passWeight;
        }
    }
#endif

    half4 albedo[4];
    albedo[0] = 0; albedo[1] = 0; albedo[2] = 0; albedo[3] = 0;
    if (withColor)
    {
        TILEBREAK_LAYER_ALBEDO(0, t0, IN.uvSplat01.xy, xz, albedo[0])
        TILEBREAK_LAYER_ALBEDO(1, t1, IN.uvSplat01.zw, xz, albedo[1])
        TILEBREAK_LAYER_ALBEDO(2, t2, IN.uvSplat23.xy, xz, albedo[2])
        TILEBREAK_LAYER_ALBEDO(3, t3, IN.uvSplat23.zw, xz, albedo[3])

        defaultSmoothness = half4(albedo[0].a, albedo[1].a, albedo[2].a, albedo[3].a);
        defaultSmoothness *= half4(_Smoothness0, _Smoothness1, _Smoothness2, _Smoothness3);
    }

    weight = dot(splatControl, 1.0h);
#ifdef TERRAIN_SPLAT_ADDPASS
    clip(weight <= 0.005h ? -1.0h : 1.0h);
#endif
    splatControl /= (weight + HALF_MIN);

    mixedDiffuse = 0.0h;
    mixedDiffuse += half4(albedo[0].rgb * splatControl.r, albedo[0].a);
    mixedDiffuse += half4(albedo[1].rgb * splatControl.g, albedo[1].a);
    mixedDiffuse += half4(albedo[2].rgb * splatControl.b, albedo[2].a);
    mixedDiffuse += half4(albedo[3].rgb * splatControl.a, albedo[3].a);

#if defined(_NORMALMAP)
    half3 n0, n1, n2, n3;
    TILEBREAK_LAYER_NORMAL(0, t0, n0)
    TILEBREAK_LAYER_NORMAL(1, t1, n1)
    TILEBREAK_LAYER_NORMAL(2, t2, n2)
    TILEBREAK_LAYER_NORMAL(3, t3, n3)
    half3 nrm = n0 * splatControl.r + n1 * splatControl.g + n2 * splatControl.b + n3 * splatControl.a;
    nrm.z += 1e-3h;
    mixedNormal = normalize(nrm);
#endif
}

#endif
