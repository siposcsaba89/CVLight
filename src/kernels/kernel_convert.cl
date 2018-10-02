

kernel void img_to_buff_rgb8(read_only image2d_t img, unsigned char * result, float element_scale,
                             int w, int h)
{
    int     x = get_global_id(0);
    int     y = get_global_id(1);
    if (x >= w || y >= h)
        break;
    float4 clr = read_imagef(img,
        (int2)(x, y));
    result[(x + y * w) * 3 + 0] = (unsigned char)clr.x * element_scale;
    result[(x + y * w) * 3 + 1] = (unsigned char)clr.y * element_scale;
    result[(x + y * w) * 3 + 2] = (unsigned char)clr.z * element_scale;
}