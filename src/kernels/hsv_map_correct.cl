#include "colour_steps.h"

kernel
void half_size_kernel(
    read_only image2d_t img,
    write_only image2d_t img_out,
    global const float * camera_white,
    int first_x,
    int first_y)
{
    const int2 position = (int2)(first_x + (int)get_global_id(0), first_y + (int)get_global_id(1));
    const int2 img_dim = get_image_dim(img_out);
    if (position.x >= img_dim.x || position.y >= img_dim.y)
        return;
    const sampler_t samplerN = CLK_NORMALIZED_COORDS_FALSE |
        CLK_ADDRESS_CLAMP_TO_EDGE |
        CLK_FILTER_NEAREST;
    float4 sum = 0.0f;
    for (int k = 0; k < 4; ++k)
        sum += clipToWhite(camera_white, read_imagef(img, samplerN, position * 2 + (int2)(k % 2, k / 2)));
    write_imagef(img_out, position, 0.25f * sum);
}

kernel
void hue_sat_correction_kernel(
    read_only image2d_t img,
    write_only image2d_t img_out,
    //camera linear rgb to adobe pro rgb matrix
    global const float * T_RGB_cam,
    global const float * camera_white,
    global const float * d_T_Sensor_Preview,
    int first_row, //of the output, img_out holds only a strip of it
    read_only image2d_t light_base, //with its numbers, see readBase
    global const float * base,
    float headroom, //how far above white the output can be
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

    int2 img_dim = get_image_dim(img_out);
    if (i < img_dim.x && j < img_dim.y)
    {
        float4 rgb = readCorrected(img, camera_white, d_T_Sensor_Preview, light_base, base, i, j + first_row);
        const float around = base[0] == 0.0f ? 1.0f : exposureRamp(rgb.w, white, black, min_black, headroom);
        rgb = toProPhoto(T_RGB_cam, camera_white, rgb);

        //hue sat correction
        rgb = hue_sat_correction(hue_sat_map, rgb);

        //exposure curv
        rgb.x = exposureRamp(rgb.x, white, black, min_black, headroom);
        rgb.y = exposureRamp(rgb.y, white, black, min_black, headroom);
        rgb.z = exposureRamp(rgb.z, white, black, min_black, headroom);
    
        //look table
        const float brighter = max(max(rgb.x, max(rgb.y, rgb.z)), 1.0f);
        rgb = hue_sat_correction(look_table, rgb / brighter) * brighter;
        write_imagef(img_out, (int2)(i, j), (float4)(clamp(rgb.xyz, 0.0f, headroom), around));
    }
}

kernel
void hue_sat_map_lt_kernel(
    read_only image2d_t img,
    write_only image2d_t img_out,
    //camera linear rgb to adobe pro rgb matrix
    global const float * T_RGB_cam,
    global const float * camera_white,
    global const float * d_T_Sensor_Preview,
    int first_row, //of the output, img_out holds only a strip of it
    read_only image2d_t light_base, //with its numbers, see readBase
    global const float * base,
    float headroom, //how far above white the output can be
    //exposure curve params
    float white,
    float black,
    float min_black,
    //look table params
    read_only image3d_t look_table)
{
    int i = get_global_id(0);
    int j = get_global_id(1);

    int2 img_dim = get_image_dim(img_out);
    if (i < img_dim.x && j < img_dim.y)
    {
        float4 rgb = readCorrected(img, camera_white, d_T_Sensor_Preview, light_base, base, i, j + first_row);
        const float around = base[0] == 0.0f ? 1.0f : exposureRamp(rgb.w, white, black, min_black, headroom);

        rgb = toProPhoto(T_RGB_cam, camera_white, rgb);

        //exposure curv
        rgb.x = exposureRamp(rgb.x, white, black, min_black, headroom);
        rgb.y = exposureRamp(rgb.y, white, black, min_black, headroom);
        rgb.z = exposureRamp(rgb.z, white, black, min_black, headroom);

        //look table
        const float brighter = max(max(rgb.x, max(rgb.y, rgb.z)), 1.0f);
        rgb = hue_sat_correction(look_table, rgb / brighter) * brighter;

        write_imagef(img_out, (int2)(i, j), (float4)(clamp(rgb.xyz, 0.0f, headroom), around));
    }
}

kernel
void hue_sat_map_kernel(
    read_only image2d_t img,
    write_only image2d_t img_out,
    //camera linear rgb to adobe pro rgb matrix
    global const float * T_RGB_cam,
    global const float * camera_white,
    global const float * d_T_Sensor_Preview,
    int first_row, //of the output, img_out holds only a strip of it
    read_only image2d_t light_base, //with its numbers, see readBase
    global const float * base,
    float headroom, //how far above white the output can be
    //hue sat map params
    read_only image3d_t hue_sat_map,
    //exposure curve params
    float white,
    float black,
    float min_black)
{
    int i = get_global_id(0);
    int j = get_global_id(1);
    
    int2 img_dim = get_image_dim(img_out);
    if (i < img_dim.x && j < img_dim.y)
    {
        float4 rgb = readCorrected(img, camera_white, d_T_Sensor_Preview, light_base, base, i, j + first_row);
        const float around = base[0] == 0.0f ? 1.0f : exposureRamp(rgb.w, white, black, min_black, headroom);
        rgb = toProPhoto(T_RGB_cam, camera_white, rgb);
    
        //hue sat correction
        rgb = hue_sat_correction(hue_sat_map, rgb);
    
        //exposure curv
        rgb.x = exposureRamp(rgb.x, white, black, min_black, headroom);
        rgb.y = exposureRamp(rgb.y, white, black, min_black, headroom);
        rgb.z = exposureRamp(rgb.z, white, black, min_black, headroom);
    
        write_imagef(img_out, (int2)(i, j), (float4)(clamp(rgb.xyz, 0.0f, headroom), around));
    }

}

kernel
void rgb_exposure_ramp_kernel(
    read_only image2d_t img,
    write_only image2d_t img_out,
    //camera linear rgb to adobe pro rgb matrix
    global const float * T_RGB_cam,
    global const float * camera_white,
    global const float * d_T_Sensor_Preview,
    int first_row, //of the output, img_out holds only a strip of it
    read_only image2d_t light_base, //with its numbers, see readBase
    global const float * base,
    float headroom, //how far above white the output can be
    //exposure curve params
    float white,
    float black,
    float min_black
    )
{
    int i = get_global_id(0);
    int j = get_global_id(1);

    int2 img_dim = get_image_dim(img_out);
    if (i < img_dim.x && j < img_dim.y)
    {
        float4 rgb = readCorrected(img, camera_white, d_T_Sensor_Preview, light_base, base, i, j + first_row);
        const float around = base[0] == 0.0f ? 1.0f : exposureRamp(rgb.w, white, black, min_black, headroom);

        rgb = toProPhoto(T_RGB_cam, camera_white, rgb);

        //exposure curv
        rgb.x = exposureRamp(rgb.x, white, black, min_black, headroom);
        rgb.y = exposureRamp(rgb.y, white, black, min_black, headroom);
        rgb.z = exposureRamp(rgb.z, white, black, min_black, headroom);

        write_imagef(img_out, (int2)(i, j), (float4)(clamp(rgb.xyz, 0.0f, headroom), around));
    }
    
}
