inline float GammaCompress_sRGB(float x)
{
    if (x <= 0.0031308f)
        return x * 12.92f;
    else
        return 1.055f * pow(x, 1.0f / 2.4f) - 0.055f;
}

inline float sampleTable(read_only image1d_t table, float x)
{
    const sampler_t linear_sampler = CLK_NORMALIZED_COORDS_FALSE |
        CLK_ADDRESS_CLAMP_TO_EDGE |
        CLK_FILTER_LINEAR;
    return read_imagef(table, linear_sampler, x * (get_image_width(table) - 1.0f) + 0.5f).x;
}

// With WIDE the colours outside sRGB stay as numbers below 0 and above 1, and the curves go on point-symmetrically there. All colours inside
// sRGB are the same with and without it.
#ifdef WIDE
inline float encoded(const float x)
{
    return x < 0.0f ? -GammaCompress_sRGB(-x) : GammaCompress_sRGB(x);
}
inline float lookCurve(read_only image1d_t curve, const float x)
{
    return x < 0.0f ? 2.0f * sampleTable(curve, 0.0f) - sampleTable(curve, sqrt(-x)) : sampleTable(curve, sqrt(x));
}
inline float userCurve(read_only image1d_t curve, const float x)
{
    if (x < 0.0f)
        return 2.0f * sampleTable(curve, 0.0f) - sampleTable(curve, -x);
    return x > 1.0f ? 2.0f * sampleTable(curve, 1.0f) - sampleTable(curve, 2.0f - x) : sampleTable(curve, x);
}
#define LIMITED(x) (x)
#define SCREEN_LIMITED(x) min(x, 1.0f)
#else
#define encoded GammaCompress_sRGB
#define lookCurve(curve, x) sampleTable(curve, sqrt(x))
#define userCurve sampleTable
#define LIMITED(x) clamp(x, 0.0f, 1.0f)
#define SCREEN_LIMITED(x) clamp(x, 0.0f, 1.0f)
#endif

// How much of a colour above white is cut at white in each channel. White light added to orange gives pink, so this is 1 for saturated red,
// orange and yellow, and 0 for nearly neutral colours such as the sky around the sun.
__attribute__((always_inline))
inline float warmShare(const float3 colour, const float highest)
{
    const float lowest = min(colour.x, min(colour.y, colour.z));
    return smoothstep(-0.1f, 0.1f, (colour.y - colour.z) / highest) * smoothstep(-0.2f, 0.0f, (colour.x - colour.y) / highest) *
        smoothstep(0.2f, 1.0f, 1.0f - lowest / highest);
}

// Other colours above white lose saturation instead of changing their hue, like clipToWhite() in colour_steps.h.
#define FADE_TO_WHITE 4.0f
__attribute__((always_inline))
inline float3 fadeToWhite(float3 colour, const float3 weights)
{
    const float highest = max(colour.x, max(colour.y, colour.z));
    if (highest <= 1.0f)
        return colour;
#ifdef WIDE
    const float brightness = max(dot(colour, weights), 0.0f);
#else
    colour = max(colour, 0.0f);
    const float brightness = dot(colour, weights);
#endif
    const float darker = brightness / highest;
    const float as_bright = brightness >= 1.0f ? 1.0f : (brightness - darker) / (1.0f - darker);
    const float neutral = min(as_bright, 1.0f - exp(FADE_TO_WHITE * (1.0f - highest)));
    return mix(mix(colour / highest, (float3)(1.0f), neutral), min(colour, 1.0f), warmShare(colour, highest));
}

// To the colours of the screen. If the hue is not kept, each channel is clipped by itself.
__attribute__((always_inline))
inline float3 toScreenColour(float3 rgb, global const float * T_Final_RGB, int keeps_hue)
{
    const float3 colour = (float3)(
        T_Final_RGB[0] * rgb.x + T_Final_RGB[1] * rgb.y + T_Final_RGB[2] * rgb.z,
        T_Final_RGB[3] * rgb.x + T_Final_RGB[4] * rgb.y + T_Final_RGB[5] * rgb.z,
        T_Final_RGB[6] * rgb.x + T_Final_RGB[7] * rgb.y + T_Final_RGB[8] * rgb.z);
    return SCREEN_LIMITED(keeps_hue ? fadeToWhite(colour, (float3)(0.2126f, 0.7152f, 0.0722f)) : colour);
}

// The numbers for the light and the colour.
#define SHADOWS 0
#define HIGHLIGHTS 1
#define CONTRAST 2
#define WHITES 3
#define SATURATION 4
#define VIBRANCE 5
#define HIGHEST 6
#define BLOWN 7 // the cube root of the brightness of blown areas, at most 1

// The curves work on the cube root of the linear brightness.
#define SHADOWS_BELOW 0.55f
#define HIGHLIGHTS_ABOVE 0.45f
#define PIVOT 0.5f
#define WHITES_REACH 0.2f // the strength of the whites at white
#define SKIN_CENTRE 0.27f
#define SKIN_WIDTH 0.25f
#define SKIN_PROTECTION 0.75f
#define PRO_PHOTO_LUMINANCE (float3)(0.2880f, 0.7119f, 0.0001f)

inline float cubeRoot(float x)
{
    return pow(max(x, 1e-15f), 1.0f / 3.0f);
}

// How much a place gets brighter when the area around it has this brightness.
__attribute__((always_inline))
inline float localGain(const float around, global const float * light)
{
    float x = around;
    if (light[HIGHEST] > 1.0f && x > HIGHLIGHTS_ABOVE)
    {
        const float t = (x - HIGHLIGHTS_ABOVE) / (1.0f - HIGHLIGHTS_ABOVE);
        const float highest = (light[HIGHEST] - HIGHLIGHTS_ABOVE) / (1.0f - HIGHLIGHTS_ABOVE);
        x = HIGHLIGHTS_ABOVE + (1.0f - HIGHLIGHTS_ABOVE) * t / (1.0f + t * (highest - 1.0f) / highest);
    }
    x = min(x, 1.0f);
    const float dark = clamp(1.0f - x / SHADOWS_BELOW, 0.0f, 1.0f);
    const float bright = clamp((x - HIGHLIGHTS_ABOVE) / (1.0f - HIGHLIGHTS_ABOVE), 0.0f, 1.0f);
    x *= 1.0f + light[SHADOWS] * dark * dark;
    x += light[HIGHLIGHTS] * bright * bright * (1.0f - bright) * (1.0f - bright);
    return x / around;
}

// An S-curve with fixed ends. The opposite contrast is its inverse.
__attribute__((always_inline))
inline float withContrast(const float v, const float contrast)
{
    if (v < PIVOT)
    {
        const float t = v / PIVOT;
        return v / (t + (1.0f - t) * contrast);
    }
    if (v > 1.0f)
        return 1.0f + (v - 1.0f) / contrast;
    const float t = (1.0f - v) / (1.0f - PIVOT);
    return 1.0f - (1.0f - PIVOT) * t / (t + (1.0f - t) * contrast);
}

// Changes the distance from grey, only as far as no channel of the screen leaves 0 to 1.
__attribute__((always_inline))
inline float3 withSaturation(const float3 rgb, global const float * light, global const float * T_Final_RGB)
{
    const float vibrance = light[VIBRANCE];
    const float3 screen = (float3)(
        T_Final_RGB[0] * rgb.x + T_Final_RGB[1] * rgb.y + T_Final_RGB[2] * rgb.z,
        T_Final_RGB[3] * rgb.x + T_Final_RGB[4] * rgb.y + T_Final_RGB[5] * rgb.z,
        T_Final_RGB[6] * rgb.x + T_Final_RGB[7] * rgb.y + T_Final_RGB[8] * rgb.z);
    const float highest = max(screen.x, max(screen.y, screen.z));
    const float lowest = min(screen.x, min(screen.y, screen.z));
    const float middle = screen.x + screen.y + screen.z - highest - lowest;
    const float grey = sqrt(max(lowest, 0.0f) / max(highest, 1e-6f)); // 0 for a pure colour
    float wanted = 1.0f + light[SATURATION];
    if (vibrance > 0.0f)
    {
        float skin = 0.0f;
        if (screen.x == highest && screen.z == lowest)
        {
            const float hue = ((middle - lowest) / max(highest - lowest, 1e-6f) - SKIN_CENTRE) / SKIN_WIDTH;
            skin = clamp(1.0f - hue * hue, 0.0f, 1.0f);
            skin *= skin;
        }
        wanted *= 1.0f + vibrance * grey * (1.0f - SKIN_PROTECTION * skin);
    }
    else
        wanted *= 1.0f + vibrance * (0.3f + 0.5f * (1.0f - grey));
    const float luminance = dot(rgb, PRO_PHOTO_LUMINANCE);
    const float room = max(min(luminance / max(luminance - lowest, 1e-6f),
        (1.0f - luminance) / max(highest - luminance, 1e-6f)) - 1.0f, 0.0f);
    float change = wanted - 1.0f;
    if (change > 0.0f)
        change *= room / max(change + room, 1e-6f);
    return min(luminance + (1.0f + change) * (rgb - luminance), 1.0f);
}

// The factor for the whites. Above 0 the whole strength makes blown areas white again when the exposure is below 0. With white
// at 1 it is 1.
__attribute__((always_inline))
inline float whitesGain(const float value, global const float * light)
{
    const float blown = light[WHITES] > 0.0f ? withContrast(light[BLOWN], light[CONTRAST]) : 1.0f;
    const float missing = (1.0f / blown - 1.0f) / WHITES_REACH;
    const float place = min(value / blown, 1.0f);
    return 1.0f + light[WHITES] * sqrt(1.0f + missing * missing) * place * place;
}

// All settings for light and colour but the exposure, on linear light after the exposure.
__attribute__((always_inline))
inline float4 applyLight(const float4 rgb, const float around, global const float * light, global const float * T_Final_RGB,
    int keeps_hue)
{
    const float brightness = 0.5f * dot(rgb.xyz, PRO_PHOTO_LUMINANCE) + 0.5f * max(rgb.x, max(rgb.y, rgb.z));
    const float before = cubeRoot(brightness);
    const float after = withContrast(before * localGain(cubeRoot(around), light), light[CONTRAST]);
    const float gain = after * whitesGain(after, light) / before;
    float3 colour = rgb.xyz * (gain * gain * gain);
    colour = min(keeps_hue ? fadeToWhite(colour, PRO_PHOTO_LUMINANCE) : colour, 1.0f);
    return (float4)(withSaturation(colour, light, T_Final_RGB), 1.0f);
}

inline float standardCurve(read_only image1d_t tone_curve, const float x)
{
    return x < 0.0f ? -sampleTable(tone_curve, -x) : sampleTable(tone_curve, x);
}

__attribute__((always_inline))
inline float4 standardTone(float4 rgb, read_only image1d_t tone_curve, global const float * T_Final_RGB, int keeps_hue)
{
    rgb.x = standardCurve(tone_curve, rgb.x);
    rgb.y = standardCurve(tone_curve, rgb.y);
    rgb.z = standardCurve(tone_curve, rgb.z);
    const float3 colour = toScreenColour(rgb.xyz, T_Final_RGB, keeps_hue);
    return (float4)(encoded(colour.x), encoded(colour.y), encoded(colour.z), 1.0f);
}

#define SATURATION_KNOTS 6

// stage: luma weights [3], chroma matrix [4], saturation knots [6], saturation gains [6]
__attribute__((always_inline))
inline float4 lookTone(const float4 rgb, read_only image1d_t look_curve, global const float * stage,
    read_only image1d_t user_curve, global const float * T_Final_RGB, int keeps_hue)
{
    const float3 colour = toScreenColour(rgb.xyz, T_Final_RGB, keeps_hue);
    const float r = lookCurve(look_curve, colour.x);
    const float g = lookCurve(look_curve, colour.y);
    const float b = lookCurve(look_curve, colour.z);

    const float luma = stage[0] * r + stage[1] * g + stage[2] * b;
    global const float * knots = stage + 7;
    global const float * gains = knots + SATURATION_KNOTS;
    const int outer = luma <= knots[0] ? 0 : SATURATION_KNOTS - 1;
    float saturation = gains[outer];
    for (int k = 0; k < SATURATION_KNOTS - 1; ++k)
    {
        if (luma > knots[k] && luma <= knots[k + 1])
            saturation = gains[k] * pow(gains[k + 1] / gains[k], (luma - knots[k]) / (knots[k + 1] - knots[k]));
    }
    const float cb = saturation * (stage[3] * (b - luma) + stage[4] * (r - luma));
    const float cr = saturation * (stage[5] * (b - luma) + stage[6] * (r - luma));
    const float r_out = luma + cr;
    const float b_out = luma + cb;
    const float g_out = (luma - stage[0] * r_out - stage[2] * b_out) / stage[1];
    return (float4)(
        userCurve(user_curve, LIMITED(r_out)),
        userCurve(user_curve, LIMITED(g_out)),
        userCurve(user_curve, LIMITED(b_out)),
        1.0f);
}
