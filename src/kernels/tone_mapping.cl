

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

kernel
void tone_mapping_kernel_sRGB(
    read_only image2d_t img,
    write_only image2d_t img_out,
    //tone mapping
    float exposure_tone,
    read_only image1d_t tone_mapping_table,
    //final image
    global const float * T_Final_RGB
    )
{
    int i = get_global_id(0);
    int j = get_global_id(1);

    int2 img_dim = get_image_dim(img_out);
    if (i < img_dim.x && j < img_dim.y)
    {
        float4 rgb = read_imagef(img, (int2)(i, j));
        //tone mapping
        const sampler_t samplerA = CLK_NORMALIZED_COORDS_FALSE |
            CLK_ADDRESS_CLAMP_TO_EDGE |
            CLK_FILTER_LINEAR;
        int table_size = get_image_width(tone_mapping_table);
        rgb.x = exposureTone(rgb.x, exposure_tone);
        rgb.x = read_imagef(tone_mapping_table, samplerA, rgb.x * (table_size - 1.0f) + 0.5f).x;
        rgb.y = exposureTone(rgb.y, exposure_tone);
        rgb.y = read_imagef(tone_mapping_table, samplerA, rgb.y * (table_size - 1.0f) + 0.5f).x;
        rgb.z = exposureTone(rgb.z, exposure_tone);
        rgb.z = read_imagef(tone_mapping_table, samplerA, rgb.z * (table_size - 1.0f) + 0.5f).x;


        //final conversion
        rgb = (float4)(
            clamp(T_Final_RGB[0] * rgb.x + T_Final_RGB[1] * rgb.y + T_Final_RGB[2] * rgb.z, 0.0f, 1.0f),
            clamp(T_Final_RGB[3] * rgb.x + T_Final_RGB[4] * rgb.y + T_Final_RGB[5] * rgb.z, 0.0f, 1.0f),
            clamp(T_Final_RGB[6] * rgb.x + T_Final_RGB[7] * rgb.y + T_Final_RGB[8] * rgb.z, 0.0f, 1.0f),
            1.0f);

        //apply srgb gamma
        write_imagef(img_out,
            (int2)(i, j),
            (float4)(
                GammaCompress_sRGB(rgb.x),
                GammaCompress_sRGB(rgb.y),
                GammaCompress_sRGB(rgb.z),
                1.0f));
    }
    
}

#define SATURATION_KNOTS 6

inline float sampleTable(read_only image1d_t table, float x)
{
    const sampler_t linear_sampler = CLK_NORMALIZED_COORDS_FALSE |
        CLK_ADDRESS_CLAMP_TO_EDGE |
        CLK_FILTER_LINEAR;
    return read_imagef(table, linear_sampler, x * (get_image_width(table) - 1.0f) + 0.5f).x;
}

// stage: luma weights [3], chroma matrix [4], saturation knots [6], saturation gains [6]
kernel
void camera_look_kernel_sRGB(
    read_only image2d_t img,
    write_only image2d_t img_out,
    float exposure,
    read_only image1d_t look_curve,
    global const float * stage,
    read_only image1d_t user_curve,
    global const float * T_Final_RGB
    )
{
    int i = get_global_id(0);
    int j = get_global_id(1);

    int2 img_dim = get_image_dim(img_out);
    if (i < img_dim.x && j < img_dim.y)
    {
        // positive exposure was applied by the exposure ramp
        const float4 rgb = read_imagef(img, (int2)(i, j)) * pow(2.0f, min(exposure, 0.0f));
        const float r = sampleTable(look_curve, sqrt(clamp(
            T_Final_RGB[0] * rgb.x + T_Final_RGB[1] * rgb.y + T_Final_RGB[2] * rgb.z, 0.0f, 1.0f)));
        const float g = sampleTable(look_curve, sqrt(clamp(
            T_Final_RGB[3] * rgb.x + T_Final_RGB[4] * rgb.y + T_Final_RGB[5] * rgb.z, 0.0f, 1.0f)));
        const float b = sampleTable(look_curve, sqrt(clamp(
            T_Final_RGB[6] * rgb.x + T_Final_RGB[7] * rgb.y + T_Final_RGB[8] * rgb.z, 0.0f, 1.0f)));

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
