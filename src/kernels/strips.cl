constant sampler_t SAMPLER = CLK_NORMALIZED_COORDS_FALSE | CLK_ADDRESS_CLAMP_TO_EDGE | CLK_FILTER_NEAREST;

kernel void strip_copy(read_only image2d_t photo, write_only image2d_t strip, int first_row)
{
    const int2 place = (int2)(get_global_id(0), get_global_id(1));
    const int2 size = get_image_dim(strip);
    if (place.x >= size.x || place.y >= size.y)
        return;
    write_imagef(strip, place, read_imagef(photo, SAMPLER, place + (int2)(0, first_row)));
}
