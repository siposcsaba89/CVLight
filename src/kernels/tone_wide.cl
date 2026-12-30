#define WIDE
#include "tone_steps.h"
#include "tone_kernels.h"

inline float linearFromScreen(const float x)
{
    const float v = fabs(x);
    return copysign(v <= 0.04045f ? v / 12.92f : pow((v + 0.055f) / 1.055f, 2.4f), x);
}

// From the wide result of the kernels above to the colours of a file.
// space: the matrix from linear sRGB [9], the exponent of its curve [1], 0 for the curve of sRGB
kernel
void to_output_space(
    read_only image2d_t img,
    write_only image2d_t img_out,
    global const float * space
    )
{
    const int2 position = (int2)(get_global_id(0), get_global_id(1));
    const int2 size = get_image_dim(img_out);
    if (position.x >= size.x || position.y >= size.y)
        return;
    const float3 screen = read_imagef(img, position).xyz;
    const float3 rgb = (float3)(linearFromScreen(screen.x), linearFromScreen(screen.y), linearFromScreen(screen.z));
    const float3 from_grey = rgb - rgb.y; // keeps greys exact
    const float3 colour = clamp(rgb.y + (float3)(
        space[0] * from_grey.x + space[1] * from_grey.y + space[2] * from_grey.z,
        space[3] * from_grey.x + space[4] * from_grey.y + space[5] * from_grey.z,
        space[6] * from_grey.x + space[7] * from_grey.y + space[8] * from_grey.z), 0.0f, 1.0f);
    const float power = space[9];
    write_imagef(img_out, position, power == 0.0f ?
        (float4)(GammaCompress_sRGB(colour.x), GammaCompress_sRGB(colour.y), GammaCompress_sRGB(colour.z), 1.0f) :
        (float4)(pow(colour, power), 1.0f));
}
