
inline float4 rgb2hsv(const float4 rgb)
{
    float4 hsv;
    hsv.z = max(rgb.x, max(rgb.y, rgb.z));

    float gap = hsv.z - min(rgb.x, min(rgb.y, rgb.z));

    if (gap > 0.0f)
    {
        if (rgb.x == hsv.z)
        {
            hsv.x = (rgb.y - rgb.z) / gap;
            if (hsv.x < 0.0f)
            {
                hsv.x += 6.0f;
            }
        }
        else if (rgb.y == hsv.z)
        {
            hsv.x = 2.0f + (rgb.z - rgb.x) / gap;
        }
        else
        {
            hsv.x = 4.0f + (rgb.x - rgb.y) / gap;
        }
        hsv.y = gap / hsv.z;
    }
    else
    {
        hsv.x = 0.0f;
        hsv.y = 0.0f;
    }
    return hsv;
}
inline float4 hsv2rgb(float4 hsv2)
{
    float4 rgb;
    if (hsv2.y > 0.0f)
    {

        if (hsv2.x < 0.0f)
            hsv2.x += 6.0f;

        if (hsv2.x >= 6.0f)
            hsv2.x -= 6.0f;

        int  i = (int)hsv2.x;
        float f = hsv2.x - (float)i;

        float p = hsv2.z * (1.0f - hsv2.y);

#define q	(hsv2.z * (1.0f - hsv2.y * f))
#define t	(hsv2.z * (1.0f - hsv2.y * (1.0f - f)))

        switch (i)
        {
        case 0: rgb.x = hsv2.z; rgb.y = t; rgb.z = p; break;
        case 1: rgb.x = q; rgb.y = hsv2.z; rgb.z = p; break;
        case 2: rgb.x = p; rgb.y = hsv2.z; rgb.z = t; break;
        case 3: rgb.x = p; rgb.y = q; rgb.z = hsv2.z; break;
        case 4: rgb.x = t; rgb.y = p; rgb.z = hsv2.z; break;
        case 5: rgb.x = hsv2.z; rgb.y = p; rgb.z = q; break;
        }

#undef q
#undef t
    }
    else
    {
        rgb.x = hsv2.z;
        rgb.y = hsv2.z;
        rgb.z = hsv2.z;
    }
    return rgb;
}



inline float4 hue_sat_correction(
    read_only image3d_t hue_sat_map,
    const float4  rgb)
{
    int4 sat_hue_val_scale = get_image_dim(hue_sat_map);

    float4 hsv = rgb2hsv(rgb);
    float hScale = (sat_hue_val_scale.y < 2) ? 0.0f : (sat_hue_val_scale.y * (1.0f / 6.0f));
    float sScale = (float)(sat_hue_val_scale.x - 1);
    float vScale = (float)(sat_hue_val_scale.z - 1);

    float hScaled = hsv.x * hScale;
    float sScaled = hsv.y * sScale;
    float vScaled = hsv.z * vScale;

    const sampler_t samplerA = CLK_NORMALIZED_COORDS_FALSE |
        CLK_ADDRESS_CLAMP_TO_EDGE |
        CLK_FILTER_LINEAR;

    float4 shift_scale = read_imagef(hue_sat_map, samplerA, (float4)(sScaled + 0.5f, hScaled + 0.5f, vScaled + 0.5f, 0.0f));

    shift_scale.x *= (6.0f / 360.0f);	// Convert to internal hue range.

    hsv.x += shift_scale.x;

    hsv.y = min(hsv.y * shift_scale.y, 1.0f);

    hsv.z = clamp(hsv.z * shift_scale.z, 0.0f, 1.0f);

    //v = hasTable ? decodeTable->Interpolate(vEncoded) : vEncoded;

    return hsv2rgb(hsv);
}

inline float exposureRamp(float x, const float white, const float black, const float min_black)
{
    float slope = 1.0f / (white - black);
    const float max_curve_x = 0.5f;
    const float max_curve_y = 1.0f / 16.0f;
    const float radius = min(min_black * max_curve_x,
        max_curve_y / slope);
    float q_scale = 0.0f;
    if (radius > 0.0f)
        q_scale = slope / (4.0f * radius);

    if (x <= black - radius)
        return 0.0f;

    if (x >= black + radius)
        return min((x - black) * slope, 1.0f);

    float y = x - (black - radius);

    return q_scale * y * y;
}


inline float2 convertToPreview(const global float * d_T_Sensor_Preview,
    int x, int y)
{
    float2 ret;
    ret.x = d_T_Sensor_Preview[0] * x + d_T_Sensor_Preview[1] * y + d_T_Sensor_Preview[2] + 0.5f;
    ret.y = d_T_Sensor_Preview[3] * x + d_T_Sensor_Preview[4] * y + d_T_Sensor_Preview[5] + 0.5f;
    return ret;
}

kernel
void hue_sat_correction_kernel(
    read_only image2d_t img,
    write_only image2d_t img_out,
    //camera linear rgb to adobe pro rgb matrix
    global const float * T_RGB_cam,
    global const float * d_T_Sensor_Preview,
    //hue sat map params
    read_only image3d_t hue_sat_map,
    //exposure curve params
    float white,
    float black,
    float min_black,
    //look table params
    read_only image3d_t look_table)
{
    int i = get_global_id(0);
    int j = get_global_id(1);
    float2 xy = convertToPreview(d_T_Sensor_Preview, i, j);
    const sampler_t samplerA = CLK_NORMALIZED_COORDS_FALSE |
        CLK_ADDRESS_CLAMP_TO_EDGE |
        CLK_FILTER_LINEAR;

    int2 img_dim = get_image_dim(img_out);
    if (i < img_dim.x && j < img_dim.y)
    {
        float4 rgb = read_imagef(img, samplerA, xy);
        rgb = (float4)(
            clamp((T_RGB_cam[0] * rgb.x + T_RGB_cam[1] * rgb.y + T_RGB_cam[2] * rgb.z), 0.0f, 1.0f),
            clamp((T_RGB_cam[3] * rgb.x + T_RGB_cam[4] * rgb.y + T_RGB_cam[5] * rgb.z), 0.0f, 1.0f),
            clamp((T_RGB_cam[6] * rgb.x + T_RGB_cam[7] * rgb.y + T_RGB_cam[8] * rgb.z), 0.0f, 1.0f),
            1.0f);

        //hue sat correction
        rgb = hue_sat_correction(hue_sat_map, rgb);

        //exposure curv
        rgb.x = exposureRamp(rgb.x, white, black, min_black);
        rgb.y = exposureRamp(rgb.y, white, black, min_black);
        rgb.z = exposureRamp(rgb.z, white, black, min_black);
    
        //look table
        rgb = hue_sat_correction(look_table, rgb);
        rgb.w = 1.0f;
        write_imagef(img_out, (int2)(i, j), clamp(rgb, 0.0f, 1.0f));
    }
}

kernel
void hue_sat_map_lt_kernel(
    read_only image2d_t img,
    write_only image2d_t img_out,
    //camera linear rgb to adobe pro rgb matrix
    global const float * T_RGB_cam,
    global const float * d_T_Sensor_Preview,
    //exposure curve params
    float white,
    float black,
    float min_black,
    //look table params
    read_only image3d_t look_table)
{
    int i = get_global_id(0);
    int j = get_global_id(1);
    float2 xy = convertToPreview(d_T_Sensor_Preview, i, j);
    const sampler_t samplerA = CLK_NORMALIZED_COORDS_FALSE |
        CLK_ADDRESS_CLAMP_TO_EDGE |
        CLK_FILTER_LINEAR;

    int2 img_dim = get_image_dim(img_out);
    if (i < img_dim.x && j < img_dim.y)
    {
        float4 rgb = read_imagef(img, samplerA, xy);

        rgb = (float4)(
            clamp((T_RGB_cam[0] * rgb.x + T_RGB_cam[1] * rgb.y + T_RGB_cam[2] * rgb.z), 0.0f, 1.0f),
            clamp((T_RGB_cam[3] * rgb.x + T_RGB_cam[4] * rgb.y + T_RGB_cam[5] * rgb.z), 0.0f, 1.0f),
            clamp((T_RGB_cam[6] * rgb.x + T_RGB_cam[7] * rgb.y + T_RGB_cam[8] * rgb.z), 0.0f, 1.0f),
            1.0f);

        //exposure curv
        rgb.x = exposureRamp(rgb.x, white, black, min_black);
        rgb.y = exposureRamp(rgb.y, white, black, min_black);
        rgb.z = exposureRamp(rgb.z, white, black, min_black);

        //look table
        rgb = hue_sat_correction(look_table, rgb);

        write_imagef(img_out, (int2)(i, j), clamp(rgb, 0.0f, 1.0f));
    }
}

kernel
void hue_sat_map_kernel(
    read_only image2d_t img,
    write_only image2d_t img_out,
    //camera linear rgb to adobe pro rgb matrix
    global const float * T_RGB_cam,
    global const float * d_T_Sensor_Preview,
    //hue sat map params
    read_only image3d_t hue_sat_map,
    //exposure curve params
    float white,
    float black,
    float min_black)
{
    int i = get_global_id(0);
    int j = get_global_id(1);
    float2 xy = convertToPreview(d_T_Sensor_Preview, i, j);
    const sampler_t samplerA = CLK_NORMALIZED_COORDS_FALSE |
        CLK_ADDRESS_CLAMP_TO_EDGE |
        CLK_FILTER_LINEAR;
    
    int2 img_dim = get_image_dim(img_out);
    if (i < img_dim.x && j < img_dim.y)
    {
        float4 rgb = read_imagef(img, samplerA, xy);
        rgb = (float4)(
            clamp((T_RGB_cam[0] * rgb.x + T_RGB_cam[1] * rgb.y + T_RGB_cam[2] * rgb.z), 0.0f, 1.0f),
            clamp((T_RGB_cam[3] * rgb.x + T_RGB_cam[4] * rgb.y + T_RGB_cam[5] * rgb.z), 0.0f, 1.0f),
            clamp((T_RGB_cam[6] * rgb.x + T_RGB_cam[7] * rgb.y + T_RGB_cam[8] * rgb.z), 0.0f, 1.0f),
            1.0f);
    
        //hue sat correction
        rgb = hue_sat_correction(hue_sat_map, rgb);
    
        //exposure curv
        rgb.x = exposureRamp(rgb.x, white, black, min_black);
        rgb.y = exposureRamp(rgb.y, white, black, min_black);
        rgb.z = exposureRamp(rgb.z, white, black, min_black);
    
        write_imagef(img_out, (int2)(i, j), clamp(rgb, 0.0f, 1.0f));
    }

}

kernel
void rgb_exposure_ramp_kernel(
    read_only image2d_t img,
    write_only image2d_t img_out,
    //camera linear rgb to adobe pro rgb matrix
    global const float * T_RGB_cam,
    global const float * d_T_Sensor_Preview,
    //exposure curve params
    float white,
    float black,
    float min_black
    )
{
    int i = get_global_id(0);
    int j = get_global_id(1);
    float2 xy = convertToPreview(d_T_Sensor_Preview, i, j);
    const sampler_t samplerA = CLK_NORMALIZED_COORDS_FALSE |
        CLK_ADDRESS_CLAMP_TO_EDGE |
        CLK_FILTER_LINEAR;

    int2 img_dim = get_image_dim(img_out);
    if (i < img_dim.x && j < img_dim.y)
    {
        float4 rgb = read_imagef(img, samplerA, xy);

        rgb = (float4)(
            clamp((T_RGB_cam[0] * rgb.x + T_RGB_cam[1] * rgb.y + T_RGB_cam[2] * rgb.z), 0.0f, 1.0f),
            clamp((T_RGB_cam[3] * rgb.x + T_RGB_cam[4] * rgb.y + T_RGB_cam[5] * rgb.z), 0.0f, 1.0f),
            clamp((T_RGB_cam[6] * rgb.x + T_RGB_cam[7] * rgb.y + T_RGB_cam[8] * rgb.z), 0.0f, 1.0f),
            1.0f);

        //exposure curv
        rgb.x = exposureRamp(rgb.x, white, black, min_black);
        rgb.y = exposureRamp(rgb.y, white, black, min_black);
        rgb.z = exposureRamp(rgb.z, white, black, min_black);

        write_imagef(img_out, (int2)(i, j), clamp(rgb, 0.0f, 1.0f));
    }
    
}


