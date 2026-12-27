#include "colour_steps.h"
#include "tone_steps.h"

#define HAS_HUE_SAT_MAP 1
#define HAS_LOOK_TABLE 2
#define HAS_LOOK 4
#define HAS_USER_CURVE 8
#define HAS_LIGHT 16
#define KEEPS_HUE 32

kernel
void picture_kernel(
    read_only image2d_t img,
    write_only image2d_t img_out,
    global const float * T_RGB_cam,
    global const float * camera_white,
    global const float * d_T_Sensor_Preview,
    read_only image2d_t light_base,
    global const float * base,
    read_only image3d_t hue_sat_map,
    read_only image3d_t look_table,
    read_only image1d_t curve,
    global const float * look_stage,
    read_only image1d_t user_curve,
    global const float * T_Final_RGB,
    global const float * light,
    int parts,
    int first_row,
    int w,
    int h,
    float headroom,
    float white,
    float black,
    float exposure)
{
    const int2 position = (int2)(get_global_id(0), get_global_id(1));
    if (position.x >= w || position.y >= h)
        return;
    float4 rgb = readCorrected(img, camera_white, d_T_Sensor_Preview, light_base, base, position.x, position.y + first_row);
    float around = base[0] == 0.0f ? 1.0f : exposureRamp(rgb.w, white, black, black, headroom);
    rgb = toProPhoto(T_RGB_cam, camera_white, rgb);
    if (parts & HAS_HUE_SAT_MAP)
        rgb = hue_sat_correction(hue_sat_map, rgb);
    rgb.x = exposureRamp(rgb.x, white, black, black, headroom);
    rgb.y = exposureRamp(rgb.y, white, black, black, headroom);
    rgb.z = exposureRamp(rgb.z, white, black, black, headroom);
    if (parts & HAS_LOOK_TABLE)
    {
        const float brighter = max(max(rgb.x, max(rgb.y, rgb.z)), 1.0f);
        rgb = hue_sat_correction(look_table, rgb / brighter) * brighter;
    }
    rgb = (float4)(clamp(rgb.xyz, 0.0f, headroom), 1.0f);

    const int keeps_hue = parts & KEEPS_HUE;
    if (parts & HAS_LOOK)
    {
        const float darker = pow(2.0f, min(exposure, 0.0f));
        rgb *= darker;
        around *= darker;
    }
    else
    {
        rgb = exposed(rgb, exposure);
        around = exposureTone(around, exposure);
    }
    if (parts & HAS_LIGHT)
        rgb = applyLight(rgb, around, light, T_Final_RGB, keeps_hue);
    if (parts & HAS_LOOK)
        rgb = lookTone(rgb, curve, look_stage, user_curve, T_Final_RGB, keeps_hue);
    else
    {
        rgb = standardTone(rgb, curve, T_Final_RGB, keeps_hue);
        if (parts & HAS_USER_CURVE)
            rgb = (float4)(sampleTable(user_curve, rgb.x), sampleTable(user_curve, rgb.y), sampleTable(user_curve, rgb.z), 1.0f);
    }
    // the driver may round halves to 8 bits in its own way, values that are exact in 8 bits are the same everywhere
    write_imagef(img_out, (int2)(position.x, position.y + first_row), rint(rgb * 255.0f) / 255.0f);
}
