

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

// To the colours of the screen. A colour above white loses saturation instead of changing its hue, like clipToWhite() in
// hsv_map_correct.cl, or each channel is clipped by itself.
#define FADE_TO_WHITE 4.0f
__attribute__((always_inline))
inline float3 toScreenColour(float3 rgb, global const float * T_Final_RGB, int keeps_hue)
{
    float3 colour = (float3)(
        T_Final_RGB[0] * rgb.x + T_Final_RGB[1] * rgb.y + T_Final_RGB[2] * rgb.z,
        T_Final_RGB[3] * rgb.x + T_Final_RGB[4] * rgb.y + T_Final_RGB[5] * rgb.z,
        T_Final_RGB[6] * rgb.x + T_Final_RGB[7] * rgb.y + T_Final_RGB[8] * rgb.z);
    const float highest = max(colour.x, max(colour.y, colour.z));
    if (keeps_hue && highest > 1.0f)
    {
        colour = max(colour, 0.0f);
        const float brightness = dot(colour, (float3)(0.2126f, 0.7152f, 0.0722f));
        const float darker = brightness / highest;
        const float as_bright = brightness >= 1.0f ? 1.0f : (brightness - darker) / (1.0f - darker);
        const float neutral = min(as_bright, 1.0f - exp(FADE_TO_WHITE * (1.0f - highest)));
        colour = mix(colour / highest, (float3)(1.0f), neutral);
    }
    return clamp(colour, 0.0f, 1.0f);
}

// a real function call with a buffer needs variable pointers in Vulkan
__attribute__((always_inline))
inline float4 standardTone(float4 rgb, float exposure, read_only image1d_t tone_curve,
    global const float * T_Final_RGB, int keeps_hue)
{
    rgb.x = sampleTable(tone_curve, exposureTone(rgb.x, exposure));
    rgb.y = sampleTable(tone_curve, exposureTone(rgb.y, exposure));
    rgb.z = sampleTable(tone_curve, exposureTone(rgb.z, exposure));
    const float3 colour = toScreenColour(rgb.xyz, T_Final_RGB, keeps_hue);
    return (float4)(GammaCompress_sRGB(colour.x), GammaCompress_sRGB(colour.y), GammaCompress_sRGB(colour.z), 1.0f);
}

kernel
void tone_mapping_kernel_sRGB(
    read_only image2d_t img,
    write_only image2d_t img_out,
    float exposure,
    read_only image1d_t tone_curve,
    global const float * T_Final_RGB,
    int keeps_hue
    )
{
    const int2 position = (int2)(get_global_id(0), get_global_id(1));
    const int2 size = get_image_dim(img_out);
    if (position.x < size.x && position.y < size.y)
        write_imagef(img_out, position, standardTone(read_imagef(img, position), exposure, tone_curve, T_Final_RGB, keeps_hue));
}

kernel
void tone_mapping_user_curve_kernel_sRGB(
    read_only image2d_t img,
    write_only image2d_t img_out,
    float exposure,
    read_only image1d_t tone_curve,
    read_only image1d_t user_curve,
    global const float * T_Final_RGB,
    int keeps_hue
    )
{
    const int2 position = (int2)(get_global_id(0), get_global_id(1));
    const int2 size = get_image_dim(img_out);
    if (position.x < size.x && position.y < size.y)
    {
        const float4 rgb = standardTone(read_imagef(img, position), exposure, tone_curve, T_Final_RGB, keeps_hue);
        write_imagef(img_out, position, (float4)(
            sampleTable(user_curve, rgb.x),
            sampleTable(user_curve, rgb.y),
            sampleTable(user_curve, rgb.z),
            1.0f));
    }
}

#define SATURATION_KNOTS 6

// stage: luma weights [3], chroma matrix [4], saturation knots [6], saturation gains [6]
kernel
void camera_look_kernel_sRGB(
    read_only image2d_t img,
    write_only image2d_t img_out,
    float exposure,
    read_only image1d_t look_curve,
    global const float * stage,
    read_only image1d_t user_curve,
    global const float * T_Final_RGB,
    int keeps_hue
    )
{
    int i = get_global_id(0);
    int j = get_global_id(1);

    int2 img_dim = get_image_dim(img_out);
    if (i < img_dim.x && j < img_dim.y)
    {
        // positive exposure was applied by the exposure ramp
        const float4 rgb = read_imagef(img, (int2)(i, j)) * pow(2.0f, min(exposure, 0.0f));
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

        write_imagef(img_out,
            (int2)(i, j),
            (float4)(
                sampleTable(user_curve, clamp(r_out, 0.0f, 1.0f)),
                sampleTable(user_curve, clamp(g_out, 0.0f, 1.0f)),
                sampleTable(user_curve, clamp(b_out, 0.0f, 1.0f)),
                1.0f));
    }
}
