#include "tone_steps.h"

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
        write_imagef(img_out, position, standardTone(exposed(read_imagef(img, position), exposure), tone_curve, T_Final_RGB, keeps_hue));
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
        const float4 rgb = standardTone(exposed(read_imagef(img, position), exposure), tone_curve, T_Final_RGB, keeps_hue);
        write_imagef(img_out, position, (float4)(
            sampleTable(user_curve, rgb.x),
            sampleTable(user_curve, rgb.y),
            sampleTable(user_curve, rgb.z),
            1.0f));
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
    global const float * light
    )
{
    const int2 position = (int2)(get_global_id(0), get_global_id(1));
    const int2 size = get_image_dim(img_out);
    if (position.x < size.x && position.y < size.y)
    {
        const float4 colour = read_imagef(img, position);
        const float4 lit = applyLight(exposed(colour, exposure), exposureTone(colour.w, exposure), light, T_Final_RGB, keeps_hue);
        const float4 rgb = standardTone(lit, tone_curve, T_Final_RGB, keeps_hue);
        write_imagef(img_out, position, (float4)(
            sampleTable(user_curve, rgb.x),
            sampleTable(user_curve, rgb.y),
            sampleTable(user_curve, rgb.z),
            1.0f));
    }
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
    int keeps_hue
    )
{
    const int2 position = (int2)(get_global_id(0), get_global_id(1));
    const int2 size = get_image_dim(img_out);
    if (position.x < size.x && position.y < size.y)
    {
        // positive exposure was applied by the exposure ramp
        const float4 rgb = read_imagef(img, position) * pow(2.0f, min(exposure, 0.0f));
        write_imagef(img_out, position, lookTone(rgb, look_curve, stage, user_curve, T_Final_RGB, keeps_hue));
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
    global const float * light
    )
{
    const int2 position = (int2)(get_global_id(0), get_global_id(1));
    const int2 size = get_image_dim(img_out);
    if (position.x < size.x && position.y < size.y)
    {
        // positive exposure was applied by the exposure ramp
        const float4 rgb = read_imagef(img, position) * pow(2.0f, min(exposure, 0.0f));
        write_imagef(img_out, position, lookTone(applyLight(rgb, rgb.w, light, T_Final_RGB, keeps_hue), look_curve, stage, user_curve, T_Final_RGB, keeps_hue));
    }
}
