

// Output pixels whose kernel window does not fit entirely inside the image
// (on any side) are set to 0, so every input read is in bounds.
inline void convolv_buff(global const unsigned char* input, global unsigned char * output,
    int width, int height, int chc, global const float * kernel_data, const int k_width, const int k_height)
{
    int i = get_global_id(0);
    int j = get_global_id(1);

    // global size is rounded up to the work-group size
    if (i >= width || j >= height)
    {
        return;
    }

    const int x0 = i - k_width / 2;
    const int y0 = j - k_height / 2;

    if (x0 < 0 || y0 < 0 || x0 + k_width > width || y0 + k_height > height)
    {
        for (int k = 0; k < chc; ++k)
        {
            output[chc * (width * j + i) + k] = 0;
        }
    }
    else
    {
        for (int k = 0; k < chc; ++k)
        {
            float res = 0.0f;
#pragma unroll
            for (int y = 0; y < k_height; ++y)
            {
#pragma unroll
                for (int x = 0; x < k_width; ++x)
                {
                    res += kernel_data[y * k_width + x] * input[chc * (width * (y0 + y) + x0 + x) + k];
                }

            }
            output[chc * (width * j + i) + k] = convert_uchar_sat_rte(res);
        }
    }

}

kernel void convolv_buff_3x3(global const unsigned char* input, global unsigned char * output,
    int width, int height, int chc, global const float * kernel_data)
{
    convolv_buff(input, output, width, height, chc, kernel_data, 3, 3);
}

kernel void convolv_buff_5x5(global const unsigned char* input, global unsigned char * output,
    int width, int height, int chc, global const float * kernel_data)
{
    convolv_buff(input, output, width, height, chc, kernel_data, 5, 5);
}

kernel void convolv_buff_nxn(global const unsigned char* input, global unsigned char * output,
    const int width, const int height, const int chc,
    global const float * kernel_data, const int k_width, const int k_height)
{
    convolv_buff(input, output, width, height, chc, kernel_data, k_width, k_height);
}



// Image version: borders are handled by the sampler (clamp to edge), so all reads
// are valid; the kernel weights are taken from kernel_data (row major, k_width x k_height).
inline void convolv_img(read_only image2d_t input, write_only image2d_t output,
    const int img_w, const int img_h,
    global const float * kernel_data, const int k_width, const int k_height)
{
    const sampler_t img_sampler = CLK_NORMALIZED_COORDS_FALSE | CLK_ADDRESS_CLAMP_TO_EDGE | CLK_FILTER_NEAREST;

    const int i = get_global_id(0);
    const int j = get_global_id(1);

    // global size is rounded up to the work-group size
    if (i >= img_w || j >= img_h)
        return;

    const int x0 = i - k_width / 2;
    const int y0 = j - k_height / 2;

    float4 res = 0.0f;
#pragma unroll
    for (int y = 0; y < k_height; ++y)
    {
#pragma unroll
        for (int x = 0; x < k_width; ++x)
        {
            res += kernel_data[y * k_width + x] *
                read_imagef(input, img_sampler, (int2)(x0 + x, y0 + y));
        }

    }
    write_imagef(output, (int2)(i, j), res);
}

kernel void convolv_img_3x3(read_only image2d_t input, write_only image2d_t output,
    const int img_w, const int img_h,
    global const float * kernel_data)
{
    convolv_img(input, output, img_w, img_h, kernel_data, 3, 3);
}

kernel void convolv_img_5x5(read_only image2d_t input, write_only image2d_t output,
    const int img_w, const int img_h,
    global const float * kernel_data)
{
    convolv_img(input, output, img_w, img_h, kernel_data, 5, 5);
}

kernel void convolv_img_nxn(read_only image2d_t input, write_only image2d_t output,
    const int img_w, const int img_h,
    global const float * kernel_data, const int k_width, const int k_height)
{
    convolv_img(input, output, img_w, img_h, kernel_data, k_width, k_height);
}

