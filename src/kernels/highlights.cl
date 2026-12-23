// Rebuilds the clipped pixels of the mosaic. A balanced value is a raw value, from black as 0 to where the sensor
// clips as 1, times the multiplier of its channel, so that a neutral colour has three equal values. The largest multiplier
// is 1.
constant sampler_t SAMPLER = CLK_NORMALIZED_COORDS_FALSE | CLK_ADDRESS_CLAMP_TO_EDGE | CLK_FILTER_NEAREST;
#define CELL 16
#define EDGE_DISTANCE 6
#define INLINE inline __attribute__((always_inline))

INLINE int mirror(int x, int n)
{
    const int period = max(2 * (n - 1), 1);
    x = (int)abs(x) % period;
    return x < n ? x : period - x;
}

/// 0 is red, 1 green and 2 blue
INLINE int channelAt(int x, int y, int pattern)
{
    return ((x + pattern) & 1) + ((y + pattern / 2) & 1);
}

INLINE float rawAt(read_only image2d_t linear_photo, int x, int y, float black)
{
    return (read_imagef(linear_photo, SAMPLER, (int2)(x, y)).x - black) / (1.0f - black);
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
            // Colours next to edges can be fringes of the lens.
            const int green = y + (channelAt(x, y, pattern) == 1 ? 0 : 1);
            const float own = rawAt(linear_photo, x, green, black);
            bool is_flat = true;
            for (int i = 0; i < 4; ++i)
            {
                const int distance = i < 2 ? -EDGE_DISTANCE : EDGE_DISTANCE;
                const float other = rawAt(linear_photo, x + (i & 1) * distance, green + (1 - (i & 1)) * distance, black);
                is_flat = is_flat && other > 0.7f * own && other < 1.4f * own;
            }
            if (highest < clipped && is_flat)
                sum += smoothstep(0.35f, 0.95f, highest) * (float4)(colour[0], colour[1], colour[2], 1.0f);
        }
    }
    vstore4(sum, cell.y * columns + cell.x, sums);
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

/// Limits hot pixels like detail_repair, then replaces clipped values. The colours are log(green / red) and log(blue / red).
kernel void highlight_repair(read_only image2d_t linear_photo, write_only image2d_t output, global const float * colours,
    int columns, int rows, int first_x, int first_y, int width, int height, int pattern, float black, float clipped,
    float red, float green, float blue, float noise_scale, float noise_offset, float limit, float scale, float offset, int is_balanced)
{
    const int2 place = (int2)(get_global_id(0), get_global_id(1));
    const int2 size = get_image_dim(output);
    if (place.x >= size.x || place.y >= size.y)
        return;
    const int x = place.x + first_x, y = place.y + first_y;
    const float multipliers[3] = {red, green, blue};
    const int channel = channelAt(mirror(x, width), mirror(y, height), pattern);
    const float multiplier = multipliers[channel];
    float own = rawAt(linear_photo, mirror(x, width), mirror(y, height), black);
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
        // The averages prefer bright neighbours, because dark ones belong to something else than this pixel.
        float weights[3] = {0.0f, 0.0f, 0.0f}, sums[3] = {0.0f, 0.0f, 0.0f}, open[3] = {0.0f, 0.0f, 0.0f};
        for (int i = 0; i < 25; ++i)
        {
            const int right = i % 5 - 2, down = i / 5 - 2;
            const int column = mirror(x + right, width), row = mirror(y + down, height);
            const int other = channelAt(column, row, pattern);
            const float value = max(rawAt(linear_photo, column, row, black), 1e-4f);
            const float weight = value * value * value * exp(-0.5f * (float)(right * right + down * down));
            weights[other] += weight;
            sums[other] += weight * value;
            open[other] += value < clipped ? weight : 0.0f;
        }
        const int a = channel == 0 ? 1 : 0, b = channel == 2 ? 1 : 2;
        const float raw_a = sums[a] / weights[a], raw_b = sums[b] / weights[b];
        const float open_a = open[a] / weights[a], open_b = open[b] / weights[b];
        const float log_a = log(raw_a * multipliers[a]), log_b = log(raw_b * multipliers[b]);

        const float2 around = coloursAt(colours, columns, rows, x, y);
        const float usual[3] = {0.0f, around.x, around.y};
        // With two known channels their ratio tells how much of the usual colour is here. One channel cannot tell it, so
        // the colour fades to neutral while the last channel comes close to clipping.
        const float usual_ratio = usual[b] - usual[a];
        const float known_share = clamp(((log_b - log_a) * usual_ratio + 0.01f) / (usual_ratio * usual_ratio + 0.01f), 0.0f, 1.0f);
        const float fade = 1.0f - smoothstep(0.4f, 1.0f, open_a > open_b ? raw_a : raw_b);
        const float share = mix(fade, known_share, min(open_a, open_b));

        const float known = max(open_a, open_b);
        const float estimate = known > 0.0f ? exp((open_a * (log_a + share * (usual[channel] - usual[a])) +
            open_b * (log_b + share * (usual[channel] - usual[b]))) / (open_a + open_b)) : 1.0f;
        balanced = clamp(mix(1.0f, estimate, known), min(balanced, 1.0f), 1.0f);
    }
    write_imagef(output, place, (is_balanced ? balanced : balanced / multiplier) * scale + offset);
}
