

kernel
void hue_sat_correction(
    read_only image2d_t img,
    write_only image2d_t img_out,
    read_only image3d_t hue_sat_map,
    int hue_division,
    int sat_division,
    int val_division)
{
    int i = get_global_id(0) + x;
    int j = get_global_id(1);
    int j = get_global_id(2);



    if (i < w && j < h)
    {
        float4 rgb = read_imagef(img, (int2)(i, j));

        float4 hsv = rgb2hsv(rgb);
        float hScale = (hue_division < 2) ? 0.0f : (hue_division * (1.0f / 6.0f));
        float sScale = (float)(sat_division - 1);
        float vScale = (float)(val_division - 1);

        float hScaled = hsv.x * hScale;
        float sScaled = hsv.y * sScale;

        const sampler_t samplerA = CLK_NORMALIZED_COORDS_FALSE |
            CLK_ADDRESS_CLAMP_TO_EDGE |
            CLK_FILTER_LINEAR;

        float4 shift_scale = read_imagef(hue_sat_map, samplerA, (float4)(sScaled + 0.5f, hScaled + 0.5f, 0.5f));

        shift_scale.x *= (6.0f / 360.0f);	// Convert to internal hue range.

        hsv.x += shift_scale.x;

        hsv.y = min(hsv.y * shift_scale.y, 1.0f);

        hsv.z = clamp(hsv.z * shift_scale.z, 0.0f, 1.0f);

        //v = hasTable ? decodeTable->Interpolate(vEncoded) : vEncoded;

        rgb = hsv2rgb(hsv);

        rgb.w = 1.0f;

        write_imagef(img_out, (int2)(i, j), clamp(rgb, 0.0f, 1.0f));
    }
    
}


