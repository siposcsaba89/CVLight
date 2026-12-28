// Rebuilds the clipped pixels of the mosaic. A balanced value is a raw value, from black as 0 to where the sensor
// clips as 1, times the multiplier of its channel, so that a neutral colour has three equal values. The largest multiplier
// is 1.
constant sampler_t SAMPLER = CLK_NORMALIZED_COORDS_FALSE | CLK_ADDRESS_CLAMP_TO_EDGE | CLK_FILTER_NEAREST;
#define CELL 16
#define EDGE_DISTANCE 6
#define XTRANS 4
#define XTRANS_BLOCK 3 // the smallest square with all colours at every place
#define XTRANS_PERIOD 6
#define INLINE inline __attribute__((always_inline))

INLINE int mirror(int x, int n)
{
    const int period = max(2 * (n - 1), 1);
    x = (int)abs(x) % period;
    return x < n ? x : period - x;
}

/// Outside of the photo a place with the same colour.
INLINE int inside(int x, int n, int pattern)
{
    if (pattern != XTRANS)
        return mirror(x, n);
    if (x < 0)
        x = (x % XTRANS_PERIOD + XTRANS_PERIOD) % XTRANS_PERIOD;
    else if (x >= n)
        x -= ((x - n) / XTRANS_PERIOD + 1) * XTRANS_PERIOD;
    return clamp(x, 0, n - 1);
}

/// 0 is red, 1 green and 2 blue
INLINE int channelAt(int x, int y, int pattern)
{
    return ((x + pattern) & 1) + ((y + pattern / 2) & 1);
}

/// The table has 2 bits for each colour, 12 colours in each number.
INLINE int xtransChannelAt(int x, int y, const uint table[3])
{
    const int row = y % XTRANS_PERIOD, column = x % XTRANS_PERIOD;
    return table[row / 2] >> (2 * (row % 2 * XTRANS_PERIOD + column)) & 3;
}

INLINE float rawAt(read_only image2d_t linear_photo, int x, int y, float black)
{
    return (read_imagef(linear_photo, SAMPLER, (int2)(x, y)).x - black) / (1.0f - black);
}

/// Colours next to edges can be fringes of the lens.
INLINE bool isFlat(read_only image2d_t linear_photo, int x, int y, float black)
{
    const float own = rawAt(linear_photo, x, y, black);
    bool is_flat = true;
    for (int i = 0; i < 4; ++i)
    {
        const int distance = i < 2 ? -EDGE_DISTANCE : EDGE_DISTANCE;
        const float other = rawAt(linear_photo, x + (i & 1) * distance, y + (1 - (i & 1)) * distance, black);
        is_flat = is_flat && other > 0.7f * own && other < 1.4f * own;
    }
    return is_flat;
}

/// For each cell the sum of the bright colours without a clipped channel, and their weight.
kernel void highlight_colours(read_only image2d_t linear_photo, global float * sums, int columns, int rows, int width, int height,
    int pattern, float black, float clipped, float red, float green, float blue)
{
    const int2 cell = (int2)(get_global_id(0), get_global_id(1));
    if (cell.x >= columns || cell.y >= rows)
        return;
    const float multipliers[3] = {red, 0.5f * green, blue};
    float4 sum = 0.0f;
    for (int y = cell.y * CELL; y < min((cell.y + 1) * CELL, height - 1); y += 2)
    {
        for (int x = cell.x * CELL; x < min((cell.x + 1) * CELL, width - 1); x += 2)
        {
            float colour[3] = {0.0f, 0.0f, 0.0f};
            float highest = 0.0f;
            for (int i = 0; i < 4; ++i)
            {
                const int column = x + (i & 1), row = y + i / 2;
                const int channel = channelAt(column, row, pattern);
                const float value = rawAt(linear_photo, column, row, black);
                highest = max(highest, value);
                colour[channel] += value * multipliers[channel];
            }
            const int green_row = y + (channelAt(x, y, pattern) == 1 ? 0 : 1);
            if (highest < clipped && isFlat(linear_photo, x, green_row, black))
                sum += smoothstep(0.35f, 0.95f, highest) * (float4)(colour[0], colour[1], colour[2], 1.0f);
        }
    }
    vstore4(sum, cell.y * columns + cell.x, sums);
}

kernel void highlight_colours_xtrans(read_only image2d_t linear_photo, global float * sums, int columns, int rows, int width, int height,
    uint table_0, uint table_1, uint table_2, float black, float clipped, float red, float green, float blue)
{
    const int2 cell = (int2)(get_global_id(0), get_global_id(1));
    if (cell.x >= columns || cell.y >= rows)
        return;
    const float multipliers[3] = {red, green, blue};
    const uint table[3] = {table_0, table_1, table_2};
    float4 sum = 0.0f;
    for (int y = cell.y * CELL; y < min((cell.y + 1) * CELL, height) - XTRANS_BLOCK + 1; y += XTRANS_BLOCK)
    {
        for (int x = cell.x * CELL; x < min((cell.x + 1) * CELL, width) - XTRANS_BLOCK + 1; x += XTRANS_BLOCK)
        {
            float colour[3] = {0.0f, 0.0f, 0.0f};
            float count[3] = {0.0f, 0.0f, 0.0f};
            float highest = 0.0f;
            int2 green_place = (int2)(x, y);
            for (int i = 0; i < XTRANS_BLOCK * XTRANS_BLOCK; ++i)
            {
                const int2 place = (int2)(x + i % XTRANS_BLOCK, y + i / XTRANS_BLOCK);
                const int channel = xtransChannelAt(place.x, place.y, table);
                const float value = rawAt(linear_photo, place.x, place.y, black);
                highest = max(highest, value);
                colour[channel] += value * multipliers[channel];
                count[channel] += 1.0f;
                green_place = channel == 1 ? place : green_place;
            }
            if (highest < clipped && isFlat(linear_photo, green_place.x, green_place.y, black))
                sum += smoothstep(0.35f, 0.95f, highest) *
                    (float4)(colour[0] / count[0], colour[1] / count[1], colour[2] / count[2], 1.0f);
        }
    }
    vstore4(sum, cell.y * columns + cell.x, sums);
}

/// 1 for each cell with a clipped pixel. A group is a cell.
kernel __attribute__((reqd_work_group_size(CELL, CELL, 1))) void highlight_clipped(read_only image2d_t linear_photo, global uint * cells,
    int columns, float black, float clipped)
{
    local uint found;
    const bool is_first = get_local_id(0) == 0 && get_local_id(1) == 0;
    if (is_first)
        found = 0;
    barrier(CLK_LOCAL_MEM_FENCE);
    const int2 place = (int2)(get_global_id(0), get_global_id(1));
    if (rawAt(linear_photo, place.x, place.y, black) >= clipped)
        atomic_or(&found, 1u);
    barrier(CLK_LOCAL_MEM_FENCE);
    if (is_first)
        cells[get_group_id(1) * columns + get_group_id(0)] = found;
}

INLINE float2 coloursAt(global const float * colours, int columns, int rows, int x, int y)
{
    const float2 place = clamp(((float2)(x, y) + 0.5f) / (float)CELL - 0.5f, 0.0f, (float2)(columns - 1, rows - 1));
    const int2 first = convert_int2(place);
    const int2 last = min(first + 1, (int2)(columns - 1, rows - 1));
    const float2 share = place - convert_float2(first);
    return mix(
        mix(vload2(first.y * columns + first.x, colours), vload2(first.y * columns + last.x, colours), share.x),
        mix(vload2(last.y * columns + first.x, colours), vload2(last.y * columns + last.x, colours), share.x), share.y);
}

/// Instead of arrays, with which the driver of the Adreno 830 fails to compile highlight_repair or gives wrong pictures.
INLINE float channelOf(float3 colour, int channel)
{
    return channel == 0 ? colour.x : channel == 1 ? colour.y : colour.z;
}

/// For each channel the weights of the pixels around, the sums of their values and the weights of those that are not clipped.
/// Bright neighbours count more, because dark ones belong to something else than this pixel.
INLINE void addAround(read_only image2d_t linear_photo, int x, int y, int width, int height, int pattern, const uint * table,
    float black, float clipped, float3 * weights, float3 * sums, float3 * open)
{
    for (int i = 0; i < 25; ++i)
    {
        const int right = i % 5 - 2, down = i / 5 - 2;
        const int column = inside(x + right, width, pattern), row = inside(y + down, height, pattern);
        const int channel = pattern == XTRANS ? xtransChannelAt(column, row, table) : channelAt(column, row, pattern);
        const float value = max(rawAt(linear_photo, column, row, black), 1e-4f);
        const float weight = value * value * value * exp(-0.5f * (float)(right * right + down * down));
        const float3 added = select((float3)(0.0f), (float3)(weight), channel == (int3)(0, 1, 2));
        *weights += added;
        *sums += added * value;
        *open += value < clipped ? added : (float3)(0.0f);
    }
}

/// Limits hot pixels like detail_repair, then replaces clipped values. The colours are log(green / red) and log(blue / red).
kernel void highlight_repair(read_only image2d_t linear_photo, write_only image2d_t output, global const float * colours,
    int columns, int rows, int first_x, int first_y, int width, int height, int pattern, uint table_0, uint table_1, uint table_2,
    float black, float clipped, float red, float green, float blue, float noise_scale, float noise_offset, float limit, float scale,
    float offset, int is_balanced)
{
    const int2 place = (int2)(get_global_id(0), get_global_id(1));
    const int2 size = get_image_dim(output);
    if (place.x >= size.x || place.y >= size.y)
        return;
    const int x = place.x + first_x, y = place.y + first_y;
    const float3 multipliers = (float3)(red, green, blue);
    const uint table[3] = {table_0, table_1, table_2};
    const bool is_xtrans = pattern == XTRANS;
    const int2 source = (int2)(inside(x, width, pattern), inside(y, height, pattern));
    const int channel = is_xtrans ? xtransChannelAt(source.x, source.y, table) : channelAt(source.x, source.y, pattern);
    const float multiplier = channelOf(multipliers, channel);
    float own = rawAt(linear_photo, source.x, source.y, black);
    if (limit > 0.0f)
    {
        float low = 1e9f, high = -1e9f;
        for (int i = 0; i < 9; ++i)
        {
            if (i == 4)
                continue;
            const float value = rawAt(linear_photo, mirror(x + i % 3 * 2 - 2, width), mirror(y + i / 3 * 2 - 2, height), black);
            low = min(low, value);
            high = max(high, value);
        }
        const float more = limit * sqrt(noise_scale * max(0.5f * (low + high), 0.0f) + noise_offset);
        own = clamp(own, low - more, high + more);
    }
    float balanced = own * multiplier;
    if (own >= clipped)
    {
        float3 weights = 0.0f, sums = 0.0f, open = 0.0f;
        addAround(linear_photo, x, y, width, height, pattern, table, black, clipped, &weights, &sums, &open);
        const int a = channel == 0 ? 1 : 0, b = channel == 2 ? 1 : 2;
        const float raw_a = channelOf(sums, a) / channelOf(weights, a), raw_b = channelOf(sums, b) / channelOf(weights, b);
        const float open_a = channelOf(open, a) / channelOf(weights, a), open_b = channelOf(open, b) / channelOf(weights, b);
        const float log_a = log(raw_a * channelOf(multipliers, a)), log_b = log(raw_b * channelOf(multipliers, b));

        const float2 around = coloursAt(colours, columns, rows, x, y);
        const float3 usual = (float3)(0.0f, around);
        const float usual_own = channelOf(usual, channel), usual_a = channelOf(usual, a), usual_b = channelOf(usual, b);
        // With two known channels their ratio tells how much of the usual colour is here. One channel cannot tell it, so
        // the colour fades to neutral while the last channel comes close to clipping.
        const float usual_ratio = usual_b - usual_a;
        const float known_share = clamp(((log_b - log_a) * usual_ratio + 0.01f) / (usual_ratio * usual_ratio + 0.01f), 0.0f, 1.0f);
        const float fade = 1.0f - smoothstep(0.4f, 1.0f, open_a > open_b ? raw_a : raw_b);
        const float share = mix(fade, known_share, min(open_a, open_b));

        const float known = max(open_a, open_b);
        const float estimate = known > 0.0f ? exp((open_a * (log_a + share * (usual_own - usual_a)) +
            open_b * (log_b + share * (usual_own - usual_b))) / (open_a + open_b)) : 1.0f;
        balanced = clamp(mix(1.0f, estimate, known), min(balanced, 1.0f), 1.0f);
    }
    write_imagef(output, place, (is_balanced ? balanced : balanced / multiplier) * scale + offset);
}

/// The last channel of the demosaiced photo becomes the share of each pixel that has a colour. Where all channels are clipped
/// it is 0. The strip is a copy of the photo from the first row on. The cells tell where clipped pixels are near.
kernel void highlight_mark(read_only image2d_t linear_photo, read_only image2d_t strip, write_only image2d_t photo,
    global const uint * cells, int columns, int first_row, int pattern, uint table_0, uint table_1, uint table_2, float black, float clipped)
{
    const int2 source = (int2)(get_global_id(0), get_global_id(1));
    const int2 place = source + (int2)(0, first_row);
    const int2 size = get_image_dim(photo);
    if (place.x >= size.x || place.y >= size.y || cells[place.y / CELL * columns + place.x / CELL] == 0)
        return;
    const uint table[3] = {table_0, table_1, table_2};
    float3 weights = 0.0f, sums = 0.0f, open = 0.0f;
    addAround(linear_photo, place.x, place.y, size.x, size.y, pattern, table, black, clipped, &weights, &sums, &open);
    const float3 shares = open / weights;
    const float share = max(shares.x, max(shares.y, shares.z));
    if (share < 1.0f)
        write_imagef(photo, place, (float4)(read_imagef(strip, SAMPLER, source).xyz, share));
}
