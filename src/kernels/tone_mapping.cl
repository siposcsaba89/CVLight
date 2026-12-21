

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
