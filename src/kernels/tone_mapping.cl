

inline float GammaCompress_sRGB(float x)
{
    if (x <= 0.0031308f)
        return x * 12.92f;
    else
        return 1.055f * pow(x, 1.0f / 2.4f) - 0.055f;
}

// dng_function_exposure_tone (dng_render.cpp): only negative exposure is applied here
// (darkening the tone curve); positive exposure is applied through the exposure ramp's
// white point (ColorParameters::calculateWhite), so it is a no-op for exposure >= 0.
float exposureTone(float x, float exposure)
{
    if (exposure < 0.0f)
    {
        const float slope = pow(2.0f, exposure);
        const float a = 16.0f / 9.0f * (1.0f - slope);
        const float b = slope - 0.5f * a;
        const float c = 1.0f - a - b;
        if (x <= 0.25f)
            return x * slope;
        else
            return (a * x + b) * x + c;
    }
    else
    {
        return x;
    }
}

inline float sampleTable(read_only image1d_t table, float x)
{
    const sampler_t linear_sampler = CLK_NORMALIZED_COORDS_FALSE |
        CLK_ADDRESS_CLAMP_TO_EDGE |
        CLK_FILTER_LINEAR;
    return read_imagef(table, linear_sampler, x * (get_image_width(table) - 1.0f) + 0.5f).x;
}

// A colour above white loses saturation instead of changing its hue, like clipToWhite() in hsv_map_correct.cl.
#define FADE_TO_WHITE 4.0f
__attribute__((always_inline))
inline float3 fadeToWhite(float3 colour, const float3 weights)
{
    const float highest = max(colour.x, max(colour.y, colour.z));
    if (highest <= 1.0f)
        return colour;
    colour = max(colour, 0.0f);
    const float brightness = dot(colour, weights);
    const float darker = brightness / highest;
    const float as_bright = brightness >= 1.0f ? 1.0f : (brightness - darker) / (1.0f - darker);
    const float neutral = min(as_bright, 1.0f - exp(FADE_TO_WHITE * (1.0f - highest)));
    return mix(colour / highest, (float3)(1.0f), neutral);
}

// To the colours of the screen. If the hue is not kept, each channel is clipped by itself.
__attribute__((always_inline))
inline float3 toScreenColour(float3 rgb, global const float * T_Final_RGB, int keeps_hue)
{
    const float3 colour = (float3)(
        T_Final_RGB[0] * rgb.x + T_Final_RGB[1] * rgb.y + T_Final_RGB[2] * rgb.z,
        T_Final_RGB[3] * rgb.x + T_Final_RGB[4] * rgb.y + T_Final_RGB[5] * rgb.z,
        T_Final_RGB[6] * rgb.x + T_Final_RGB[7] * rgb.y + T_Final_RGB[8] * rgb.z);
    return clamp(keeps_hue ? fadeToWhite(colour, (float3)(0.2126f, 0.7152f, 0.0722f)) : colour, 0.0f, 1.0f);
}

// The numbers for the light and the colour.
#define SHADOWS 0
#define HIGHLIGHTS 1
#define CONTRAST 2
#define WHITES 3
#define SATURATION 4
#define VIBRANCE 5
#define HIGHEST 6

// The curves work on the cube root of the linear brightness.
#define SHADOWS_BELOW 0.55f
#define HIGHLIGHTS_ABOVE 0.45f
#define PIVOT 0.5f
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
    return clamp(luminance + (1.0f + change) * (rgb - luminance), 0.0f, 1.0f);
}

// All settings for light and colour but the exposure, on linear light after the exposure.
__attribute__((always_inline))
inline float4 applyLight(const float4 rgb, const float around, global const float * light, global const float * T_Final_RGB,
    int keeps_hue)
{
    const float brightness = 0.5f * dot(rgb.xyz, PRO_PHOTO_LUMINANCE) + 0.5f * max(rgb.x, max(rgb.y, rgb.z));
    const float before = cubeRoot(brightness);
    float after = withContrast(before * localGain(cubeRoot(around), light), light[CONTRAST]);
    const float white = min(after, 1.0f);
    after *= 1.0f + light[WHITES] * white * white;
    const float gain = after / before;
    float3 colour = rgb.xyz * (gain * gain * gain);
    colour = clamp(keeps_hue ? fadeToWhite(colour, PRO_PHOTO_LUMINANCE) : colour, 0.0f, 1.0f);
    return (float4)(withSaturation(colour, light, T_Final_RGB), 1.0f);
}

// a real function call with a buffer needs variable pointers in Vulkan
__attribute__((always_inline))
inline float4 exposed(const float4 rgb, float exposure)
{
    return (float4)(exposureTone(rgb.x, exposure), exposureTone(rgb.y, exposure), exposureTone(rgb.z, exposure), 1.0f);
}

__attribute__((always_inline))
inline float4 standardTone(float4 rgb, read_only image1d_t tone_curve, global const float * T_Final_RGB, int keeps_hue)
{
    rgb.x = sampleTable(tone_curve, rgb.x);
    rgb.y = sampleTable(tone_curve, rgb.y);
    rgb.z = sampleTable(tone_curve, rgb.z);
    const float3 colour = toScreenColour(rgb.xyz, T_Final_RGB, keeps_hue);
    return (float4)(GammaCompress_sRGB(colour.x), GammaCompress_sRGB(colour.y), GammaCompress_sRGB(colour.z), 1.0f);
}

// The driver may round halves to an 8-bit image in its own way. Values that are exact in 8 bits are the same everywhere.
__attribute__((always_inline))
inline void writeTone(write_only image2d_t img_out, const int2 position, const float4 colour, const int first_row, const int in_8_bits)
{
    write_imagef(img_out, (int2)(position.x, position.y + first_row), in_8_bits ? rint(colour * 255.0f) / 255.0f : colour);
}

kernel
void tone_mapping_kernel_sRGB(
    read_only image2d_t img,
    write_only image2d_t img_out,
    float exposure,
    read_only image1d_t tone_curve,
    global const float * T_Final_RGB,
    int keeps_hue,
    int first_row,
    int in_8_bits
    )
{
    const int2 position = (int2)(get_global_id(0), get_global_id(1));
    const int2 size = get_image_dim(img);
    if (position.x < size.x && position.y < size.y)
        writeTone(img_out, position, standardTone(exposed(read_imagef(img, position), exposure), tone_curve, T_Final_RGB, keeps_hue),
            first_row, in_8_bits);
}

kernel
void tone_mapping_user_curve_kernel_sRGB(
    read_only image2d_t img,
    write_only image2d_t img_out,
    float exposure,
    read_only image1d_t tone_curve,
    read_only image1d_t user_curve,
    global const float * T_Final_RGB,
    int keeps_hue,
    int first_row,
    int in_8_bits
    )
{
    const int2 position = (int2)(get_global_id(0), get_global_id(1));
    const int2 size = get_image_dim(img);
    if (position.x < size.x && position.y < size.y)
    {
        const float4 rgb = standardTone(exposed(read_imagef(img, position), exposure), tone_curve, T_Final_RGB, keeps_hue);
        writeTone(img_out, position, (float4)(
            sampleTable(user_curve, rgb.x),
            sampleTable(user_curve, rgb.y),
            sampleTable(user_curve, rgb.z),
            1.0f), first_row, in_8_bits);
    }
}

kernel
void light_tone_kernel_sRGB(
    read_only image2d_t img,
    write_only image2d_t img_out,
    float exposure,
    read_only image1d_t tone_curve,
    read_only image1d_t user_curve,
    global const float * T_Final_RGB,
    int keeps_hue,
    global const float * light,
    int first_row,
    int in_8_bits
    )
{
    const int2 position = (int2)(get_global_id(0), get_global_id(1));
    const int2 size = get_image_dim(img);
    if (position.x < size.x && position.y < size.y)
    {
        const float4 colour = read_imagef(img, position);
        const float4 lit = applyLight(exposed(colour, exposure), exposureTone(colour.w, exposure), light, T_Final_RGB, keeps_hue);
        const float4 rgb = standardTone(lit, tone_curve, T_Final_RGB, keeps_hue);
        writeTone(img_out, position, (float4)(
            sampleTable(user_curve, rgb.x),
            sampleTable(user_curve, rgb.y),
            sampleTable(user_curve, rgb.z),
            1.0f), first_row, in_8_bits);
    }
}

#define SATURATION_KNOTS 6

// stage: luma weights [3], chroma matrix [4], saturation knots [6], saturation gains [6]
__attribute__((always_inline))
inline float4 lookTone(const float4 rgb, read_only image1d_t look_curve, global const float * stage,
    read_only image1d_t user_curve, global const float * T_Final_RGB, int keeps_hue)
{
    const float3 colour = toScreenColour(rgb.xyz, T_Final_RGB, keeps_hue);
    const float r = sampleTable(look_curve, sqrt(colour.x));
    const float g = sampleTable(look_curve, sqrt(colour.y));
    const float b = sampleTable(look_curve, sqrt(colour.z));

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
        sampleTable(user_curve, clamp(r_out, 0.0f, 1.0f)),
        sampleTable(user_curve, clamp(g_out, 0.0f, 1.0f)),
        sampleTable(user_curve, clamp(b_out, 0.0f, 1.0f)),
        1.0f);
}

kernel
void camera_look_kernel_sRGB(
    read_only image2d_t img,
    write_only image2d_t img_out,
    float exposure,
    read_only image1d_t look_curve,
    global const float * stage,
    read_only image1d_t user_curve,
    global const float * T_Final_RGB,
    int keeps_hue,
    int first_row,
    int in_8_bits
    )
{
    const int2 position = (int2)(get_global_id(0), get_global_id(1));
    const int2 size = get_image_dim(img);
    if (position.x < size.x && position.y < size.y)
    {
        // positive exposure was applied by the exposure ramp
        const float4 rgb = read_imagef(img, position) * pow(2.0f, min(exposure, 0.0f));
        writeTone(img_out, position, lookTone(rgb, look_curve, stage, user_curve, T_Final_RGB, keeps_hue), first_row, in_8_bits);
    }
}

kernel
void light_look_kernel_sRGB(
    read_only image2d_t img,
    write_only image2d_t img_out,
    float exposure,
    read_only image1d_t look_curve,
    global const float * stage,
    read_only image1d_t user_curve,
    global const float * T_Final_RGB,
    int keeps_hue,
    global const float * light,
    int first_row,
    int in_8_bits
    )
{
    const int2 position = (int2)(get_global_id(0), get_global_id(1));
    const int2 size = get_image_dim(img);
    if (position.x < size.x && position.y < size.y)
    {
        // positive exposure was applied by the exposure ramp
        const float4 rgb = read_imagef(img, position) * pow(2.0f, min(exposure, 0.0f));
        writeTone(img_out, position, lookTone(applyLight(rgb, rgb.w, light, T_Final_RGB, keeps_hue), look_curve, stage, user_curve,
            T_Final_RGB, keeps_hue), first_row, in_8_bits);
    }
}
