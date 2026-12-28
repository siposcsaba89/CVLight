/// The offsets of the repeating pattern, then of the columns, then of the rows.
inline __attribute__((always_inline)) float blackOffsetAt(global const float * offsets, int pattern_columns, int pattern_rows, int columns,
    int column, int row)
{
    const int of_columns = pattern_columns * pattern_rows;
    return offsets[row % pattern_rows * pattern_columns + column % pattern_columns] + offsets[of_columns + column] +
        offsets[of_columns + columns + row];
}

kernel
void linearize(read_only image2d_t img,write_only image2d_t img_out, float black_level, float scale,
        global const float * black_offsets, int pattern_columns, int pattern_rows,
        int x, int y, 
        int w, int h)
{
    int i = get_global_id(0) + x;
    int j = get_global_id(1) + y;
    if (i < x + w && j < y + h)
    {
        const sampler_t img_sampler = CLK_NORMALIZED_COORDS_FALSE | CLK_ADDRESS_CLAMP_TO_EDGE | CLK_FILTER_NEAREST;
        float clr = read_imagef(img, img_sampler, (float2)(i, j)).x * scale - black_level -
            blackOffsetAt(black_offsets, pattern_columns, pattern_rows, w, i - x, j - y);
        write_imagef(img_out, (int2)(i - x, j - y), clamp(clr, 0.0f, 1.0f));
    }
    
}


kernel
void linearize_reorder(read_only image2d_t img, write_only image2d_t img_out, float black_level, float scale,
    global uchar * bayer_pattern_matrix,
    int bpms_x, int bpms_y,
    int x, int y,
    int w, int h)
{
    int i = get_global_id(0) * 2 + x;
    int j = get_global_id(1) * 2 + y;
    {
        bool green_1 = false;
        for (int k = 0; k < 2; ++k)
        {
            for (int l = 0; l < 2; ++l)
            {

                if (i + l < x + w && j + k < y + h)
                {
                    const sampler_t img_sampler = CLK_NORMALIZED_COORDS_FALSE | CLK_ADDRESS_CLAMP_TO_EDGE | CLK_FILTER_NEAREST;

                    float clr = read_imagef(img, img_sampler, (float2)(i + l, j + k)).x * scale - black_level;
                    ////clr = 1.0f;
                    uchar color = bayer_pattern_matrix[((j + k) % bpms_y) * bpms_x + ((i + l) % bpms_x)];
                    if (color == 0)
                        write_imagef(img_out, (int2)(i - x + 0, j - y + 0), clamp(clr, 0.0f, 1.0f));
                    else if (color == 2)
                        write_imagef(img_out, (int2)(i - x + 1, j - y + 1), clamp(clr, 0.0f, 1.0f));
                    else if (color == 1 && green_1 == false)
                    {
                        write_imagef(img_out, (int2)(i - x + 1, j - y + 0), clamp(clr, 0.0f, 1.0f));
                        green_1 = true;
                    }
                    else if (color == 1 && green_1 == true)
                    {
                        write_imagef(img_out, (int2)(i - x + 0, j - y + 1), clamp(clr, 0.0f, 1.0f));
                    }
                    else
                        write_imagef(img_out, (int2)(i - x + l, j - y + k), 1.0f);
                    //write_imagef(img_out, (int2)(i - x + l, j - y + k), clr);

                }
            }
        }
    }

}


kernel
void linearize_with_lut(
    read_only image2d_t img, 
    write_only image2d_t img_out,
    float black_level, float scale,
    global const float * black_offsets, int pattern_columns, int pattern_rows,
    global ushort * lut,
    int lut_size,
    int x, int y,
    int w, int h,
    int max_val)
{
    int i = get_global_id(0) + x;
    int j = get_global_id(1) + y;
    if (i < x + w && j < y + h)
    {
        const sampler_t img_sampler = CLK_NORMALIZED_COORDS_FALSE | CLK_ADDRESS_CLAMP_TO_EDGE | CLK_FILTER_NEAREST;

        // Recover the integer raw code. The image is read as UNORM, so v * max_val can land
        // just below the integer code; round to nearest (a plain cast truncates and would
        // index one LUT entry too low). Index is clamped to the last table entry, as in
        // the DNG SDK (dng_linearize_plane: x = Min (x, lutEntries - 1); x = lut [x]).
        int orig_c = convert_int_sat_rte(read_imagef(img, img_sampler, (int2)(i, j)).x * (float)max_val);
        orig_c = clamp(orig_c, 0, lut_size - 1);

        float orig_color = lut[orig_c] / (float)max_val;
        float clr = orig_color * scale - black_level -
            blackOffsetAt(black_offsets, pattern_columns, pattern_rows, w, i - x, j - y);
        write_imagef(img_out, (int2)(i - x, j - y), clamp(clr, 0.0f, 1.0f));
    }

}

// Rounds like the exact division by 65535, which a / does not on every device.
#define TO_UNORM16 0x1.0001p-16f

// The same for 16-bit samples in a buffer, first is the place of the first one.
kernel
void linearize_samples(
    global const ushort * samples,
    write_only image2d_t img_out,
    int first, int samples_per_row,
    float black_level, float scale,
    global const float * black_offsets, int pattern_columns, int pattern_rows,
    int x, int y,
    int w, int h)
{
    const int i = get_global_id(0);
    const int j = get_global_id(1);
    if (i < w && j < h)
    {
        const float clr = samples[first + (j + y) * samples_per_row + i + x] * TO_UNORM16 * scale - black_level -
            blackOffsetAt(black_offsets, pattern_columns, pattern_rows, w, i, j);
        write_imagef(img_out, (int2)(i, j), clamp(clr, 0.0f, 1.0f));
    }
}

kernel
void linearize_samples_with_lut(
    global const ushort * samples,
    write_only image2d_t img_out,
    int first, int samples_per_row,
    float black_level, float scale,
    global const float * black_offsets, int pattern_columns, int pattern_rows,
    global const ushort * lut,
    int lut_size,
    int x, int y,
    int w, int h)
{
    const int i = get_global_id(0);
    const int j = get_global_id(1);
    if (i < w && j < h)
    {
        const int code = min((int)samples[first + (j + y) * samples_per_row + i + x], lut_size - 1);
        const float clr = lut[code] * TO_UNORM16 * scale - black_level -
            blackOffsetAt(black_offsets, pattern_columns, pattern_rows, w, i, j);
        write_imagef(img_out, (int2)(i, j), clamp(clr, 0.0f, 1.0f));
    }
}

int mirrored(int x, int n)
{
    const int period = max(2 * (n - 1), 1);
    x = (int)abs(x) % period;
    return x < n ? x : period - x;
}

/// The part of a photo with three colours for each pixel that starts at the first one, mirrored outside of the photo.
kernel
void part_of_colours(read_only image2d_t photo, write_only image2d_t output, int first_x, int first_y)
{
    const sampler_t nearest = CLK_NORMALIZED_COORDS_FALSE | CLK_ADDRESS_CLAMP_TO_EDGE | CLK_FILTER_NEAREST;
    const int2 place = (int2)(get_global_id(0), get_global_id(1));
    const int2 size = get_image_dim(output), photo_size = get_image_dim(photo);
    if (place.x >= size.x || place.y >= size.y)
        return;
    const int2 source = (int2)(mirrored(place.x + first_x, photo_size.x), mirrored(place.y + first_y, photo_size.y));
    write_imagef(output, place, (float4)(read_imagef(photo, nearest, source).xyz, 1.0f));
}
