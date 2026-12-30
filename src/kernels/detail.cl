// The steps of the detail image around the demosaic and the block filter. They work on one tile, whose pixels outside
// of the photo are mirrored, or repeated for X-Trans. The noise model starts with the as-shot multipliers and the offset of the brightness,
// then come 4 numbers for each band of each channel (brightness, red - green, blue - green), then the sum of all bands of the
// brightness, and for each level the sums of the bands that are left in red - green and blue - green.
constant sampler_t SAMPLER = CLK_NORMALIZED_COORDS_FALSE | CLK_ADDRESS_CLAMP_TO_EDGE | CLK_FILTER_NEAREST;
#define BANDS 6
#define FIRST_BAND 4
#define ALL_BANDS (3 * BANDS)
#define REMAINING (ALL_BANDS + 1)
#define SMALL 8
#define BLUR_RADIUS 4 // of the blur for the sharpening

#define INLINE inline __attribute__((always_inline))

INLINE float4 at(read_only image2d_t image, int2 place)
{
    return read_imagef(image, SAMPLER, place);
}

INLINE int mirror(int x, int n)
{
    const int period = max(2 * (n - 1), 1);
    x = (int)abs(x) % period;
    return x < n ? x : period - x;
}

INLINE float brightness(float3 colour)
{
    return (colour.x + 2.0f * colour.y + colour.z) * 0.25f;
}

/// local holds the mean colour and the brightness with the offset
INLINE float varianceAt(global const float * noise, float4 local_mean, int entry)
{
    const float4 k = vload4(entry, noise + FIRST_BAND);
    return (dot(k.xyz, local_mean.xyz) + k.w) / (4.0f * local_mean.w);
}

INLINE float variance(global const float * noise, float4 local_mean, int channel, int band)
{
    return varianceAt(noise, local_mean, channel * BANDS + band);
}

/// Limits single pixels to the range of the neighbours of the same colour, widened by the noise.
kernel void detail_repair(read_only image2d_t linear_photo, write_only image2d_t output, float black, float white, int first_x, int first_y,
    int width, int height, float noise_scale, float noise_offset, float limit)
{
    const int2 place = (int2)(get_global_id(0), get_global_id(1));
    const int x = place.x + first_x, y = place.y + first_y;
    float low = 1e9f, high = -1e9f, own = 0.0f;
    for (int row = -2; row <= 2; row += 2)
    {
        for (int column = -2; column <= 2; column += 2)
        {
            const float value = min(at(linear_photo, (int2)(mirror(x + column, width), mirror(y + row, height))).x, white);
            if (row == 0 && column == 0)
                own = value;
            else
            {
                low = min(low, value);
                high = max(high, value);
            }
        }
    }
    const float scale = 1.0f / (white - black);
    own = (own - black) * scale;
    low = (low - black) * scale;
    high = (high - black) * scale;
    const float width_of_noise = limit * sqrt(noise_scale * max(0.5f * (low + high), 0.0f) + noise_offset);
    write_imagef(output, place, clamp(own, low - width_of_noise, high + width_of_noise));
}

/// For X-Trans, without a limit. Outside of the photo the pattern of 6 pixels goes on.
INLINE int repeated(int x, int n)
{
    if (x < 0)
        x = (x % 6 + 6) % 6;
    else if (x >= n)
        x -= ((x - n) / 6 + 1) * 6;
    return clamp(x, 0, n - 1);
}

kernel void detail_part_of_xtrans(read_only image2d_t linear_photo, write_only image2d_t output, float black, float white, int first_x,
    int first_y, int width, int height)
{
    const int2 place = (int2)(get_global_id(0), get_global_id(1));
    const int2 source = (int2)(repeated(place.x + first_x, width), repeated(place.y + first_y, height));
    write_imagef(output, place, (min(at(linear_photo, source).x, white) - black) / (white - black));
}

/// A symmetric filter in one direction. The weights start with the one of the middle.
/// Only the part of the tile that is needed, with an edge for the steps after it.
INLINE bool isOutside(int2 place, int2 size, int edge)
{
    return any(place < edge) || any(place >= size - edge);
}

kernel void detail_blur(read_only image2d_t input, write_only image2d_t output, global const float * weights, int first_weight,
    int radius, int step_x, int step_y, int edge)
{
    const int2 place = (int2)(get_global_id(0), get_global_id(1));
    if (isOutside(place, get_image_dim(input), edge))
        return;
    float4 sum = at(input, place) * weights[first_weight];
    for (int i = 1; i <= radius; ++i)
    {
        const int2 distance = (int2)(step_x, step_y) * i;
        sum += (at(input, place + distance) + at(input, place - distance)) * weights[first_weight + i];
    }
    write_imagef(output, place, sum);
}

/// The blurred camera colours become the mean colour with the multipliers and the brightness with the offset.
kernel void detail_local_mean(read_only image2d_t blurred, write_only image2d_t output, global const float * noise)
{
    const int2 place = (int2)(get_global_id(0), get_global_id(1));
    const float3 mean = max(at(blurred, place).xyz * vload3(0, noise), 0.0f);
    write_imagef(output, place, (float4)(mean, brightness(mean) + noise[3]));
}

INLINE float rootOfBrightness(read_only image2d_t colours, int2 place, global const float * noise)
{
    return sqrt(max(brightness(at(colours, place).xyz * vload3(0, noise)) + noise[3], 0.0f));
}

/// The square root of the brightness, single pixels limited to the range of the neighbours, and its variance.
kernel void detail_brightness(read_only image2d_t colours, read_only image2d_t local_mean, write_only image2d_t output,
    write_only image2d_t output_variance, global const float * noise, float strength, float limit)
{
    const int2 place = (int2)(get_global_id(0), get_global_id(1));
    const float v = strength * varianceAt(noise, at(local_mean, place), ALL_BANDS);
    float low = 1e9f, high = -1e9f;
    for (int row = -1; row <= 1; ++row)
    {
        for (int column = -1; column <= 1; ++column)
        {
            if (row == 0 && column == 0)
                continue;
            const float value = rootOfBrightness(colours, place + (int2)(column, row), noise);
            low = min(low, value);
            high = max(high, value);
        }
    }
    const float more = limit * sqrt(v);
    write_imagef(output, place, clamp(rootOfBrightness(colours, place, noise), low - more, high + more));
    write_imagef(output_variance, place, v);
}

kernel void detail_half(read_only image2d_t input, write_only image2d_t output)
{
    const int2 place = (int2)(get_global_id(0), get_global_id(1));
    const int2 first = place * 2;
    write_imagef(output, place, 0.25f * (at(input, first) + at(input, first + (int2)(1, 0)) + at(input, first + (int2)(0, 1)) +
        at(input, first + (int2)(1, 1))));
}

kernel void detail_removed(read_only image2d_t before, read_only image2d_t after, write_only image2d_t output, int edge)
{
    const int2 place = (int2)(get_global_id(0), get_global_id(1));
    if (!isOutside(place, get_image_dim(before), edge))
        write_imagef(output, place, at(before, place) - at(after, place));
}

/// What the filter of the smaller image changed against the larger one.
kernel void detail_difference(read_only image2d_t larger, read_only image2d_t smaller, write_only image2d_t output)
{
    const int2 place = (int2)(get_global_id(0), get_global_id(1));
    const int2 first = place * 2;
    write_imagef(output, place, at(smaller, place) - 0.25f * (at(larger, first) + at(larger, first + (int2)(1, 0)) +
        at(larger, first + (int2)(0, 1)) + at(larger, first + (int2)(1, 1))));
}

/// Instead of an array: the driver of the Adreno 830 calculates wrong with arrays whose index is only known at run time.
INLINE float componentOf(float4 values, int index)
{
    return index == 0 ? values.x : index == 1 ? values.y : index == 2 ? values.z : values.w;
}

/// Adds the difference, enlarged to twice its size with a bicubic filter.
kernel void detail_add_larger(read_only image2d_t input, read_only image2d_t difference, write_only image2d_t output)
{
    const int2 place = (int2)(get_global_id(0), get_global_id(1));
    const float4 near = (float4)(-0.03515625f, 0.26171875f, 0.87890625f, -0.10546875f);
    const int2 first = (place + 1) / 2 - 2;
    const float4 columns = (place.x & 1) ? near.wzyx : near, rows = (place.y & 1) ? near.wzyx : near;
    float sum = 0.0f;
    for (int row = 0; row < 4; ++row)
        for (int column = 0; column < 4; ++column)
            sum += at(difference, first + (int2)(column, row)).x * componentOf(columns, column) * componentOf(rows, row);
    write_imagef(output, place, at(input, place).x + sum);
}

/// The colour differences, divided so that their noise depends less on the brightness, and the clean brightness.
kernel void detail_colour_start(read_only image2d_t colours, read_only image2d_t clean, read_only image2d_t local_mean,
    read_only image2d_t variances, write_only image2d_t output, global const float * noise, float bias)
{
    const int2 place = (int2)(get_global_id(0), get_global_id(1));
    const float3 colour = at(colours, place).xyz * vload3(0, noise);
    const float y = at(clean, place).x;
    const float t = max(at(local_mean, place).w, 0.25f * noise[3]);
    const float root = y + bias * at(variances, place).x / (2.0f * sqrt(t));
    const float scale = 0.5f / sqrt(max(root * root, 0.25f * noise[3]));
    write_imagef(output, place, (float4)((colour.x - colour.y) * scale, (colour.z - colour.y) * scale, y, 0.0f));
}

/// One level of the edge-avoiding wavelet: the smoother colours and what was taken out of them.
kernel void detail_colour_level(read_only image2d_t input, read_only image2d_t local_mean, write_only image2d_t output,
    write_only image2d_t taken, global const float * noise, int level, int step, float strength, float range_brightness, float range_colour,
    int edge)
{
    const int2 place = (int2)(get_global_id(0), get_global_id(1));
    if (isOutside(place, get_image_dim(input), edge))
        return;
    const float weights[3] = {0.375f, 0.25f, 0.0625f};
    const float4 mean = at(local_mean, place);
    const float4 own = at(input, place);
    const float2 remaining = (float2)(varianceAt(noise, mean, REMAINING + 2 * level), varianceAt(noise, mean, REMAINING + 2 * level + 1));
    const float2 per_colour = 1.0f / (range_colour * range_colour * strength * remaining);
    const float per_brightness = 1.0f / (range_brightness * range_brightness * variance(noise, mean, 0, 0));
    float4 sum = 0.0f;
    for (int row = -2; row <= 2; ++row)
    {
        for (int column = -2; column <= 2; ++column)
        {
            const float4 other = at(input, place + (int2)(column, row) * step);
            const float4 difference = other - own;
            const float distance = difference.z * difference.z * per_brightness + dot(difference.xy * difference.xy, per_colour);
            const float weight = weights[abs(row)] * weights[abs(column)] * native_exp(-0.5f * distance);
            sum += weight * (float4)(other.xy, 0.0f, 1.0f);
        }
    }
    const float2 smooth = sum.xy / sum.w;
    write_imagef(output, place, (float4)(smooth, own.z, 0.0f));
    write_imagef(taken, place, (float4)(own.xy - smooth, 0.0f, 0.0f));
}

/// Keeps the part of the taken colours that is stronger than the noise.
kernel void detail_colour_keep(read_only image2d_t taken, read_only image2d_t local_mean, global float * kept, global const float * noise,
    int level, int step, float strength, float limit, int edge)
{
    const int2 place = (int2)(get_global_id(0), get_global_id(1));
    const int2 size = get_image_dim(taken);
    if (isOutside(place, size, edge))
        return;
    const float rest[3] = {0.75f, 0.19f, 0.06f};
    const float share = level < BANDS - 1 ? 1.0f : rest[level - BANDS + 1];
    const int band = min(level, BANDS - 1);
    const float4 mean = at(local_mean, place);
    float2 energy = 0.0f;
    for (int row = -2; row <= 2; ++row)
    {
        for (int column = -2; column <= 2; ++column)
        {
            const float2 value = at(taken, place + (int2)(column, row) * step).xy;
            energy += value * value;
        }
    }
    energy /= 25.0f * strength * share * (float2)(variance(noise, mean, 1, band), variance(noise, mean, 2, band));
    const float gain = max(0.0f, 1.0f - limit / max(0.5f * (energy.x + energy.y), 1e-9f));
    const int index = place.y * size.x + place.x;
    const float2 before = level == 0 || (step == 1 && level == 3) ? (float2)(0.0f) : vload2(index, kept);
    vstore2(before + gain * at(taken, place).xy, index, kept);
}

/// The middle of the tile in 1/8 of the size, for the levels that need the whole photo.
kernel void detail_colour_small(read_only image2d_t input, write_only image2d_t output, int margin, int first_x, int first_y,
    int columns, int rows)
{
    const int2 place = (int2)(get_global_id(0), get_global_id(1));
    if (place.x >= columns || place.y >= rows)
        return;
    float4 sum = 0.0f;
    for (int row = 0; row < SMALL; ++row)
        for (int column = 0; column < SMALL; ++column)
            sum += at(input, place * SMALL + margin + (int2)(column, row));
    write_imagef(output, place + (int2)(first_x, first_y), sum / (float)(SMALL * SMALL));
}

/// What the levels in the small image changed.
kernel void detail_colour_change(read_only image2d_t before, read_only image2d_t smooth, global const float * kept, write_only image2d_t output)
{
    const int2 place = (int2)(get_global_id(0), get_global_id(1));
    const int2 size = get_image_dim(before);
    if (place.x >= size.x || place.y >= size.y)
        return;
    const float2 change = vload2(place.y * size.x + place.x, kept) + at(smooth, place).xy - at(before, place).xy;
    write_imagef(output, place, (float4)(change, 0.0f, 0.0f));
}

/// Red, green and blue without noise, as shot.
INLINE float3 cleanColour(int2 place, read_only image2d_t clean, read_only image2d_t smooth, global const float * kept, float offset)
{
    const int2 size = get_image_dim(clean);
    const int2 inside = clamp(place, (int2)(0, 0), size - 1);
    const float root = at(clean, inside).x;
    const float2 difference = (vload2(inside.y * size.x + inside.x, kept) + at(smooth, inside).xy) * 2.0f * sqrt(max(root * root, 0.25f * offset));
    const float green = root * root - offset - 0.25f * (difference.x + difference.y);
    return (float3)(green + difference.x, green, green + difference.y);
}

/// fringes: centre x and y, 1 / unit, 7 terms of red, x and y by which all of red is moved, the same for blue, as in readPhoto().
INLINE float2 movedBy(float2 place, global const float * fringes, global const float * terms)
{
    const float2 from_centre = place - vload2(0, fringes);
    const float distance = length(from_centre) * fringes[2];
    float change = 0.0f;
    for (int i = 6; i >= 0; --i)
        change = change * distance + terms[i];
    return clamp(from_centre * change + (float2)(terms[7], terms[8]), -23.0f, 23.0f);
}

kernel void detail_clean_colours(read_only image2d_t clean, read_only image2d_t smooth, global const float * kept, write_only image2d_t output,
    global const float * noise, int edge)
{
    const int2 place = (int2)(get_global_id(0), get_global_id(1));
    if (!isOutside(place, get_image_dim(clean), edge))
        write_imagef(output, place, (float4)(cleanColour(place, clean, smooth, kept, noise[3]), at(clean, place).x));
}

/// Red and blue of a Bayer pattern move to where they would be without the fringes of the lens. Catmull-Rom between pixels of the same colour.
INLINE float4 cubic(float x)
{
    return 0.5f * (float4)(
        -x * (1.0f - x) * (1.0f - x),
        x * x * (3.0f * x - 5.0f) + 2.0f,
        x * (x * (4.0f - 3.0f * x) + 1.0f),
        x * x * (x - 1.0f));
}

kernel void detail_move_colours(read_only image2d_t mosaic, write_only image2d_t output, global const float * fringes, int pattern, int first_x,
    int first_y)
{
    const int2 place = (int2)(get_global_id(0), get_global_id(1));
    const int colour = ((place.y + pattern / 2) & 1) + ((place.x + (pattern & 1)) & 1);
    if (colour == 1)
    {
        write_imagef(output, place, at(mosaic, place));
        return;
    }
    const float2 in_photo = convert_float2(place + (int2)(first_x, first_y)) + 0.5f;
    const float2 moved = 0.5f * movedBy(in_photo, fringes, fringes + (colour == 0 ? 3 : 12));
    const float2 corner = floor(moved);
    const float4 across = cubic(moved.x - corner.x);
    const float4 down = cubic(moved.y - corner.y);
    const int2 first = place + 2 * (convert_int2(corner) - 1);
    const int2 size = get_image_dim(mosaic);
    float sum = 0.0f, low = 1e9f, high = -1e9f;
    for (int row = 0; row < 4; ++row)
    {
        const int y = mirror(first.y + 2 * row, size.y);
        const float a = at(mosaic, (int2)(mirror(first.x, size.x), y)).x;
        const float b = at(mosaic, (int2)(mirror(first.x + 2, size.x), y)).x;
        const float c = at(mosaic, (int2)(mirror(first.x + 4, size.x), y)).x;
        const float d = at(mosaic, (int2)(mirror(first.x + 6, size.x), y)).x;
        sum += (row == 0 ? down.x : row == 1 ? down.y : row == 2 ? down.z : down.w) * dot(across, (float4)(a, b, c, d));
        if (row == 1 || row == 2)
        {
            low = min(low, min(b, c));
            high = max(high, max(b, c));
        }
    }
    sum = clamp(sum, low, high); // no dark or bright rims in only one colour
    write_imagef(output, place, (float4)(sum));
}

INLINE float greenBetween(read_only image2d_t colours, float2 place)
{
    const float2 corner = floor(place);
    const float2 part = place - corner;
    const int2 first = convert_int2(corner);
    const float upper = mix(at(colours, first).y, at(colours, first + (int2)(1, 0)).y, part.x);
    const float lower = mix(at(colours, first + (int2)(0, 1)).y, at(colours, first + (int2)(1, 1)).y, part.x);
    return mix(upper, lower, part.y);
}

#define DARKEST 0.002f

/// Red and blue without the green of the place where they would be without the fringes of the lens, relative to the brightness. So a small
/// light has its colour as far as it reaches.
kernel void detail_edges(read_only image2d_t colours, write_only image2d_t output, global const float * noise, global const float * fringes,
    int first_x, int first_y, int edge)
{
    const int2 place = (int2)(get_global_id(0), get_global_id(1));
    if (isOutside(place, get_image_dim(colours), edge))
        return;
    const float4 colour = at(colours, place);
    const float2 in_photo = convert_float2(place + (int2)(first_x, first_y)) + 0.5f;
    const float2 own = convert_float2(place);
    const float red = greenBetween(colours, own - movedBy(in_photo, fringes, fringes + 3));
    const float blue = greenBetween(colours, own - movedBy(in_photo, fringes, fringes + 12));
    const float2 difference = (colour.xz - (float2)(red, blue)) / max(colour.w * colour.w, DARKEST);
    write_imagef(output, place, (float4)(difference, 0.0f, 0.0f));
}

#define ORDER(a, b) { const float2 lower = min(v##a, v##b); v##b = max(v##a, v##b); v##a = lower; }

/// The demosaicing guesses wrong colours on fine details. They stand alone among the pixels around them. A real thin line has at least two
/// more pixels of its colour there, so only what goes beyond the third lowest and the third highest of nine is taken away.
kernel void detail_edges_clean(read_only image2d_t edges, read_only image2d_t colours, global float * kept, global const float * noise, int edge)
{
    const int2 place = (int2)(get_global_id(0), get_global_id(1));
    const int2 size = get_image_dim(edges);
    if (isOutside(place, size, edge))
        return;
    const float2 own = at(edges, place).xy;
    float2 v0 = at(edges, place + (int2)(-2, -2)).xy, v1 = at(edges, place + (int2)(0, -2)).xy, v2 = at(edges, place + (int2)(2, -2)).xy;
    float2 v3 = at(edges, place + (int2)(-2, 0)).xy, v4 = own, v5 = at(edges, place + (int2)(2, 0)).xy;
    float2 v6 = at(edges, place + (int2)(-2, 2)).xy, v7 = at(edges, place + (int2)(0, 2)).xy, v8 = at(edges, place + (int2)(2, 2)).xy;
    ORDER(0, 1); ORDER(3, 4); ORDER(6, 7); ORDER(1, 2); ORDER(4, 5); ORDER(7, 8);
    ORDER(0, 1); ORDER(3, 4); ORDER(6, 7); ORDER(0, 3); ORDER(3, 6); ORDER(0, 3);
    ORDER(1, 4); ORDER(4, 7); ORDER(1, 4); ORDER(2, 5); ORDER(5, 8); ORDER(2, 5);
    ORDER(1, 3); ORDER(5, 7); ORDER(2, 6); ORDER(2, 3); ORDER(5, 6);
    const int index = place.y * size.x + place.x;
    const float root = at(colours, place).w;
    const float scale = 0.5f * max(root * root, DARKEST) / sqrt(max(root * root, 0.25f * noise[3]));
    vstore2(vload2(index, kept) + (clamp(own, v2, v6) - own) * scale, index, kept);
}

/// What a tile knows about a pixel before it is sharpened.
typedef struct
{
    float brightness, blurred; /// clean, as square roots
    float low, high; /// of the neighbours
    float share; /// how much of the sharpening the pixel gets
    float rest; /// the brightness with the noise that comes back
    float3 colour; /// as it is stored: the root for the colours and the two differences
} Pixel;

INLINE float sharpened(Pixel p, float amount, float halo)
{
    const float y = p.brightness;
    const float range = halo * (p.high - p.low);
    return clamp(y + amount * p.share * (y - p.blurred), min(p.low - range, y), max(p.high + range, y)) - y + p.rest;
}

INLINE Pixel pixelAt(int2 place, read_only image2d_t colours, read_only image2d_t clamped, read_only image2d_t clean, read_only image2d_t blurred,
    read_only image2d_t variances, read_only image2d_t local_mean, read_only image2d_t grain_1, read_only image2d_t grain_2,
    read_only image2d_t grain_3, read_only image2d_t grain_4, read_only image2d_t smooth, global const float * kept,
    global const float * noise, global const float * settings)
{
    const float opacity = settings[0], colour_opacity = settings[1];
    const float mask = settings[4], mask_floor = settings[5], largest = settings[6];

    Pixel p;
    const float y = at(clean, place).x;
    float energy = 0.0f, low = 1e9f, high = -1e9f;
    for (int row = -1; row <= 1; ++row)
    {
        for (int column = -1; column <= 1; ++column)
        {
            const int2 other = place + (int2)(column, row);
            const float value = at(clean, other).x;
            const float edge = value - at(blurred, other).x;
            energy += edge * edge;
            if (row != 0 || column != 0)
            {
                low = min(low, value);
                high = max(high, value);
            }
        }
    }
    const float v = at(variances, place).x * settings[7];
    const float edge = sqrt(energy / 9.0f) / (mask * sqrt(v) + mask_floor);
    p.brightness = y;
    p.blurred = at(blurred, place).x;
    p.low = low;
    p.high = high;
    p.share = smoothstep(0.5f, 2.0f, edge);

    const float removed = at(clamped, place).x - y;
    const float grain = settings[8] * removed + settings[9] * at(grain_1, place).x + settings[10] * at(grain_2, place).x +
        settings[11] * at(grain_3, place).x + settings[12] * at(grain_4, place).x;
    const float t = max(at(local_mean, place).w, 0.25f * noise[3]);
    const float bias = v / (2.0f * sqrt(t));
    const float original = rootOfBrightness(colours, place, noise);
    p.rest = mix(original, y + bias + grain, opacity);

    const float root = y + opacity * bias;
    const float3 colour = at(colours, place).xyz * vload3(0, noise);
    const float2 own = (float2)(colour.x - colour.y, colour.z - colour.y) * (0.5f / sqrt(max(root * root, 0.25f * noise[3])));
    float2 difference = own;
    if (colour_opacity > 0.0f)
        difference = mix(own, vload2(place.y * get_image_width(clean) + place.x, kept) + at(smooth, place).xy, colour_opacity);
    p.colour = (float3)(root / largest, difference / (4.0f * largest) + 0.5f);
    return p;
}

/// Writes the middle of the tile: the finished root of the brightness, the one for the colours, and the colour differences.
kernel void detail_store(read_only image2d_t colours, read_only image2d_t clamped, read_only image2d_t clean, read_only image2d_t blurred,
    read_only image2d_t variances, read_only image2d_t local_mean, read_only image2d_t grain_1, read_only image2d_t grain_2,
    read_only image2d_t grain_3, read_only image2d_t grain_4, read_only image2d_t smooth, global const float * kept,
    write_only image2d_t output, global const float * noise, global const float * settings, int margin, int first_x, int first_y,
    int columns, int rows)
{
    const int2 target = (int2)(get_global_id(0), get_global_id(1));
    if (target.x >= columns || target.y >= rows)
        return;
    const Pixel p = pixelAt(target + margin, colours, clamped, clean, blurred, variances, local_mean, grain_1, grain_2, grain_3, grain_4,
        smooth, kept, noise, settings);
    write_imagef(output, target + (int2)(first_x, first_y), (float4)(sharpened(p, settings[2], settings[3]) / settings[6], p.colour));
}

/// The same without the sharpening, for detail_sharpen.
kernel void detail_keep(read_only image2d_t colours, read_only image2d_t clamped, read_only image2d_t clean, read_only image2d_t blurred,
    read_only image2d_t variances, read_only image2d_t local_mean, read_only image2d_t grain_1, read_only image2d_t grain_2,
    read_only image2d_t grain_3, read_only image2d_t grain_4, read_only image2d_t smooth, global const float * kept,
    write_only image2d_t output, write_only image2d_t output_colours, global const float * noise, global const float * settings, int margin,
    int first_x, int first_y, int columns, int rows)
{
    const int2 target = (int2)(get_global_id(0), get_global_id(1));
    if (target.x >= columns || target.y >= rows)
        return;
    const Pixel p = pixelAt(target + margin, colours, clamped, clean, blurred, variances, local_mean, grain_1, grain_2, grain_3, grain_4,
        smooth, kept, noise, settings);
    write_imagef(output, target + (int2)(first_x, first_y), (float4)(p.share, p.rest, 0.0f, 0.0f));
    write_imagef(output_colours, target + (int2)(first_x, first_y), (float4)(p.colour, 1.0f));
}

/// The clean brightness, also of the edge around the photo that the blur needs. Tiles agree where they overlap.
kernel void detail_keep_brightness(read_only image2d_t clean, write_only image2d_t output, int margin, int first_x, int first_y,
    int columns, int rows)
{
    const int2 target = (int2)(get_global_id(0), get_global_id(1));
    if (target.x < columns && target.y < rows)
        write_imagef(output, target + (int2)(first_x, first_y), at(clean, target + margin));
}

/// Turns a stored value into the camera colour times red, green and blue. Black is what the photo stores for black.
INLINE float3 finishedColour(float4 stored, int2 place, read_only image2d_t change, global const float * noise, float largest,
    float colour_opacity, float3 scales, float black)
{
    const float finished = max(stored.x * largest, 0.0f);
    const float root = stored.y * largest;
    float2 difference = (stored.zw - 0.5f) * (4.0f * largest);
    if (colour_opacity > 0.0f)
    {
        const float2 small = (convert_float2(place) + 0.5f) / (float)SMALL - 0.5f;
        const float2 corner = floor(small);
        const float2 part = small - corner;
        const int2 first = convert_int2(corner);
        const float2 upper = mix(at(change, first).xy, at(change, first + (int2)(1, 0)).xy, part.x);
        const float2 lower = mix(at(change, first + (int2)(0, 1)).xy, at(change, first + (int2)(1, 1)).xy, part.x);
        difference += colour_opacity * mix(upper, lower, part.y);
    }
    difference *= 2.0f * sqrt(max(root * root, 0.25f * noise[3]));
    const float own_green = finished * finished - noise[3] - 0.25f * (difference.x + difference.y);
    const float3 colour = (float3)(own_green + difference.x, own_green, own_green + difference.y) / vload3(0, noise) * scales;
    return clamp(black + (1.0f - black) * colour, 0.0f, 1.0f);
}

/// Writes the brightness that detail_store writes, into a strip from the first row on. The steps of the blur are those of detail_blur,
/// so every bit is the same.
kernel void detail_sharpen(read_only image2d_t brightness, read_only image2d_t kept, write_only image2d_t strip, int first_row,
    global const float * weights, int first_weight, float amount, float halo, float largest)
{
    const int2 target = (int2)(get_global_id(0), get_global_id(1));
    const int2 place = target + (int2)(0, first_row);
    const int2 middle = place + BLUR_RADIUS;
    float rows[2 * BLUR_RADIUS + 1];
    for (int row = 0; row <= 2 * BLUR_RADIUS; ++row)
    {
        const int2 start = middle + (int2)(0, row - BLUR_RADIUS);
        rows[row] = at(brightness, start).x * weights[first_weight];
        for (int i = 1; i <= BLUR_RADIUS; ++i)
            rows[row] += (at(brightness, start + (int2)(i, 0)).x + at(brightness, start - (int2)(i, 0)).x) * weights[first_weight + i];
    }
    Pixel p;
    p.blurred = rows[BLUR_RADIUS] * weights[first_weight];
    for (int i = 1; i <= BLUR_RADIUS; ++i)
        p.blurred += (rows[BLUR_RADIUS + i] + rows[BLUR_RADIUS - i]) * weights[first_weight + i];
    p.low = 1e9f;
    p.high = -1e9f;
    for (int row = -1; row <= 1; ++row)
    {
        for (int column = -1; column <= 1; ++column)
        {
            if (row == 0 && column == 0)
                continue;
            const float value = at(brightness, middle + (int2)(column, row)).x;
            p.low = min(p.low, value);
            p.high = max(p.high, value);
        }
    }
    p.brightness = at(brightness, middle).x;
    const float4 own = at(kept, place);
    p.share = own.x;
    p.rest = own.y;
    write_imagef(strip, target, sharpened(p, amount, halo) / largest);
}

/// The strip is from detail_sharpen, the colours are from detail_keep.
kernel void detail_finish_sharpened(read_only image2d_t strip, read_only image2d_t colours, write_only image2d_t photo, int first_row,
    read_only image2d_t change, global const float * noise, float largest, float colour_opacity, float red, float green, float blue,
    float black)
{
    const int2 source = (int2)(get_global_id(0), get_global_id(1));
    const int2 place = source + (int2)(0, first_row);
    const float4 kept = at(colours, place);
    const float4 stored = (float4)(at(strip, source).x, kept.xyz);
    const float3 colour = finishedColour(stored, place, change, noise, largest, colour_opacity, (float3)(red, green, blue), black);
    write_imagef(photo, place, (float4)(colour, kept.w));
}

/// The strip is a copy of the photo from the first row on.
kernel void detail_finish(read_only image2d_t strip, write_only image2d_t photo, int first_row, read_only image2d_t change,
    global const float * noise, float largest, float colour_opacity, float red, float green, float blue, float black)
{
    const int2 source = (int2)(get_global_id(0), get_global_id(1));
    const int2 place = source + (int2)(0, first_row);
    const float3 colour = finishedColour(at(strip, source), place, change, noise, largest, colour_opacity, (float3)(red, green, blue), black);
    write_imagef(photo, place, (float4)(colour, 1.0f));
}
