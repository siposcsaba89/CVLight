#include "rounding.h"



kernel void img_to_buff_rgb8(
    read_only image2d_t img, 
    global unsigned char * result, 
    int w, int h, int first_row)
{
    int x = get_global_id(0);
    int y = get_global_id(1);
    if (x >= w || y >= h)
        return;
    const sampler_t img_sampler = CLK_NORMALIZED_COORDS_FALSE | CLK_ADDRESS_CLAMP_TO_EDGE | CLK_FILTER_NEAREST;

    float4 clr = read_imagef(img,
        img_sampler,
        (float2)(x, y));
    const float3 rounded = roundedTo8Bits(clr.xyz, (int2)(x, y + first_row));
    result[(x + y * w) * 3 + 0] = convert_uchar_sat(rounded.x);
    result[(x + y * w) * 3 + 1] = convert_uchar_sat(rounded.y);
    result[(x + y * w) * 3 + 2] = convert_uchar_sat(rounded.z);
}

kernel void img_to_buff_rgba8(
    read_only image2d_t img,
    global unsigned char * result,
    int w, int h, int first_row)
{
    int x = get_global_id(0);
    int y = get_global_id(1);
    if (x >= w || y >= h)
        return;
    const sampler_t img_sampler = CLK_NORMALIZED_COORDS_FALSE | CLK_ADDRESS_CLAMP_TO_EDGE | CLK_FILTER_NEAREST;

    float4 clr = read_imagef(img, img_sampler, (int2)(x, y));
    const float3 rounded = roundedTo8Bits(clr.xyz, (int2)(x, y + first_row));
    result[(x + y * w) * 4 + 0] = convert_uchar_sat(rounded.x);
    result[(x + y * w) * 4 + 1] = convert_uchar_sat(rounded.y);
    result[(x + y * w) * 4 + 2] = convert_uchar_sat(rounded.z);
    result[(x + y * w) * 4 + 3] = 255;
}

// Rounding gives back the exact values of an image with 16-bit channels.
kernel void img_to_buff_rgb16(
    read_only image2d_t img,
    global ushort * result,
    float element_scale,
    int w, int h)
{
    int x = get_global_id(0);
    int y = get_global_id(1);
    if (x >= w || y >= h)
        return;
    const sampler_t img_sampler = CLK_NORMALIZED_COORDS_FALSE | CLK_ADDRESS_CLAMP_TO_EDGE | CLK_FILTER_NEAREST;

    float4 clr = read_imagef(img, img_sampler, (int2)(x, y));
    result[(x + y * w) * 3 + 0] = convert_ushort_sat_rte(clr.x * element_scale);
    result[(x + y * w) * 3 + 1] = convert_ushort_sat_rte(clr.y * element_scale);
    result[(x + y * w) * 3 + 2] = convert_ushort_sat_rte(clr.z * element_scale);
}
