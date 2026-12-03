# Tilebreak

Anti-tiling for URP terrain. A terrain layer repeats its texture every few metres and the repetition shows. Tilebreak
reads each layer through hex cells or noise-picked variants, each with its own offset and rotation, and blends them by the
layer's own height so a stone stays a whole stone and the switch to the dirt beside it stays sharp. A macro scale mixed in
by world noise covers what is seen from afar. It ships as a Terrain Lit shader and as a shader library for your own.

## Requirements

- Unity 6000.3 or later, URP 17.3 or later.

## Install

Add to `Packages/manifest.json`:

```json
"com.realdegrees.tilebreak": "https://github.com/realdegrees/tilebreak.git?path=Packages/com.realdegrees.tilebreak#v0.1.0"
```

## Setup

Make a material on *Tilebreak/Terrain Lit*, assign it as the terrain's material, and switch **Hex tiling** on. Set each
terrain layer's Smoothness (breakup) and Metallic (cell rotation) as described below.

## Terrain shader

Put *Tilebreak/Terrain Lit* on a material, assign it as the terrain's material, and switch a mode on:

| Setting (keyword) | What it does |
|---|---|
| Hex tiling (`_TILEBREAK_HEX`) | Three overlapping hex cells per pixel, each turned and shifted (Mikkelsen, Practical Real-Time Hex-Tiling). |
| Noise-picked variants (`_TILEBREAK_VARIANTS`) | Cheaper: a low-frequency noise picks between eight shifted, turned copies of the tile and blends the two nearest (Quilez, Texture Repetition). |
| Macro variation (`_TILEBREAK_MACRO`) | The same layer at a larger, non-integer scale, mixed in by world noise, with a tint ramp, against repetition seen from afar. |

With none on, the shader reads the layers as URP's Terrain Lit does.

| Property | What it does |
|---|---|
| Cells per tile | How many hex cells fit one tile (hex), or the frequency of the variant noise. |
| Sharpness | How thin the band is in which taps still share a pixel. Higher is a sharper switch. |
| Height contrast | How much a tap's height outweighs its cell weight in that choice. |
| Macro scale, strength, noise size, tints | How large the macro layer is, how far it mixes in, the metres its noise varies over, and the tint range. |

A layer's tile breakup and cell rotation are its **Smoothness** and **Metallic** on the terrain layer: breakup 0 leaves
the tile exactly as authored, 1 breaks it up fully; rotation 0 keeps cells upright, 1 turns them freely. A layer with a
mask map reads its smoothness and metallic from the mask, so these are free to carry this. The layer's mask map blue
channel is the height the blend follows; a layer without one blends by cell weight alone.

## Shader library

Include the library before the shader's constant buffer, declare the keywords, and put the properties it needs into
your `UnityPerMaterial` buffer with `TILEBREAK_MATERIAL_PROPERTIES`:

```hlsl
#pragma shader_feature_local_fragment _TILEBREAK_HEX
#pragma shader_feature_local_fragment _TILEBREAK_VARIANTS
#pragma shader_feature_local_fragment _TILEBREAK_MACRO

#include "Packages/com.realdegrees.tilebreak/Shaders/Tilebreak.hlsl"

CBUFFER_START(UnityPerMaterial)
    TILEBREAK_MATERIAL_PROPERTIES
CBUFFER_END

TilebreakTaps t = TILEBREAK_MAKE_TAPS(uv, rotation, breakup);
float3 w = TILEBREAK_TAP_WEIGHTS(t, float3(h0, h1, h2));   // h: each tap's height, 0 to 1
half4 color = 0;
for (int k = 0; k < TILEBREAK_TAPS; k++)
    color += w[k] * TILEBREAK_SAMPLE(_MainTex, sampler_MainTex, t, k);
```

`TILEBREAK_TAPS` is 3 for hex, 2 for variants and 1 when off, so a loop over it costs nothing when breakup is off. A tap
carries its own rotation (`t.cs[k]`): turn a normal's xy by `(cs.x, -cs.y)` after sampling. `TILEBREAK_ACTIVE` is
defined when any mode is on. The functions underneath (`TilebreakMakeTaps`, `TilebreakTapWeights`, ...) take the
properties as arguments if you keep them under other names.

### With a parallax terrain shader

A shader that already marches layer heights (the Terrain Depth package's parallax, for one) can read its layers through
these taps. Include `Tilebreak.hlsl` before that shader's input file, in every pass, and add
`TILEBREAK_MATERIAL_PROPERTIES` to the buffer through the input file's `TERRAIN_DEPTH_MATERIAL_PROPERTIES` define.

## License

MIT, see [LICENSE](LICENSE).
