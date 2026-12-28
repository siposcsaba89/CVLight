// The demosaic for X-Trans sensors. tools/xtrans/prototype.py of PixelLight is its model.
constant sampler_t SAMPLER = CLK_NORMALIZED_COORDS_FALSE | CLK_ADDRESS_CLAMP_TO_EDGE | CLK_FILTER_NEAREST;
#define INLINE inline __attribute__((always_inline))
#define GREEN 1
#define PERIOD 6

// Each group makes GROUP x GROUP pixels from a tile with HALO more on each side. Places count from the corner of the tile.
// Backwards from the output: the last colours need the second green 2 pixels around, that needs the first green 2 pixels
// around, and that needs the mosaic 4 pixels around.
#define GROUP 16
#define HALO 8
#define TILE (GROUP + 2 * HALO)
#define FIRST_GREEN 4
#define FIRST_SECOND_GREEN 6
#define GREENS (TILE - 2 * FIRST_GREEN)
#define SECOND_GREENS (TILE - 2 * FIRST_SECOND_GREEN)

#define CHANGE_REACH 4
#define CHANGE_WIDTH 2
#define LINES (GREENS + 2 * CHANGE_WIDTH)
#define DIRECTION_NOISE 1e-3f
#define OWN_COLOUR_SHARE (1.0f / 3.0f)
#define COLOUR_SIGMA 1.6f
#define COLOUR_STRETCH 2.0f
#define SIMILAR_GREEN 4.0f // in standard deviations of the noise
#define SMALLEST_NOISE 1e-4f
#define SECOND_GREEN_SHARE 0.6f

/// Outside of the photo the nearest place with the same colour, so that the pattern goes on.
INLINE int repeated(int x, int n)
{
    if (x < 0)
        x = (x % PERIOD + PERIOD) % PERIOD;
    else if (x >= n)
        x -= ((x - n) / PERIOD + 1) * PERIOD;
    return clamp(x, 0, n - 1);
}

/// The table has 2 bits for each colour, 12 colours in each number.
INLINE uint tableAt(uint3 table, int x, int y)
{
    const uint two_rows = y < 2 ? table.x : y < 4 ? table.y : table.z;
    return two_rows >> (2 * (y % 2 * PERIOD + x)) & 3;
}

/// Colours of 16 places in a row or a column, 2 bits each, from the start of the pattern.
INLINE uint lineOf(uint3 table, int line, bool horizontal)
{
    uint colours = 0;
    for (int i = 0; i < PERIOD; ++i)
        colours |= (horizontal ? tableAt(table, i, line) : tableAt(table, line, i)) << (2 * i);
    return colours | colours << 12 | colours << 24;
}

INLINE uint colourIn(uint line, int place)
{
    return line >> (2 * place) & 3;
}

/// Sum of the weighted differences of the pairs with the same colour, and of their weights.
INLINE float2 pairs(float4 from, float4 to, uint different_colours, float4 weights)
{
    const uint4 is_different = (uint4)(different_colours) >> (uint4)(0, 2, 4, 6) & 3;
    const float4 used = select(weights, 0.0f, is_different != 0);
    return (float2)(dot(fabs(to - from), used), dot(used, 1.0f));
}

/// Sum of the changes from one pixel to the next around a place, from pairs of the same colour 1 to 3 pixels apart, and
/// their weight. The line starts 4 pixels before the place. The weights are exp(-square(distance of the middle) / 8).
INLINE float2 changeAlong(local const float * mosaic, int index, int step, uint line)
{
    const float4 first = (float4)(mosaic[index - 4 * step], mosaic[index - 3 * step], mosaic[index - 2 * step], mosaic[index - step]);
    const float4 second = (float4)(mosaic[index], mosaic[index + step], mosaic[index + 2 * step], mosaic[index + 3 * step]);
    const float last = mosaic[index + 4 * step];
    const uint one = line ^ line >> 2, two = line ^ line >> 4, three = line ^ line >> 6;
    const float2 from_one = pairs(first, (float4)(first.yzw, second.x), one, (float4)(0.21626517f, 0.45783336f, 0.75483960f, 0.96923323f)) +
        pairs(second, (float4)(second.yzw, last), one >> 8, (float4)(0.96923323f, 0.75483960f, 0.45783336f, 0.21626517f));
    const float2 from_two = pairs(first, (float4)(first.zw, second.xy), two, (float4)(0.32465247f, 0.60653066f, 0.88249690f, 1.0f)) +
        pairs(second, (float4)(second.zw, last, 0.0f), two >> 8, (float4)(0.88249690f, 0.60653066f, 0.32465247f, 0.0f));
    const float2 from_three = pairs(first, (float4)(first.w, second.xyz), three, (float4)(0.45783336f, 0.75483960f, 0.96923323f, 0.96923323f)) +
        pairs(second, (float4)(second.w, last, 0.0f, 0.0f), three >> 8, (float4)(0.75483960f, 0.45783336f, 0.0f, 0.0f));
    return from_one + from_two * (float2)(1.0f / 4.0f, 1.0f / 2.0f) + from_three * (float2)(1.0f / 9.0f, 1.0f / 3.0f);
}

INLINE float weighted(local const float * sums, int index, int before_2, int before_1, int behind_1, int behind_2)
{
    return sums[index] + 0.60653066f * (sums[index + before_1] + sums[index + behind_1]) +
        0.13533528f * (sums[index + before_2] + sums[index + behind_2]);
}

INLINE float changeAcross(local const float * sums, local const float * counts, int along, int across, int along_phase, int across_phase)
{
    const float sum = weighted(sums, (across + CHANGE_WIDTH) * GREENS + along, -2 * GREENS, -GREENS, GREENS, 2 * GREENS);
    const float change = sum / counts[across_phase * PERIOD + along_phase];
    return change * change + DIRECTION_NOISE * DIRECTION_NOISE;
}

INLINE float greenBeside(local const float * mosaic, int index, int side)
{
    return 0.25f * (3.0f * mosaic[index + side] + mosaic[index - 2 * side] +
        OWN_COLOUR_SHARE * (4.0f * mosaic[index] - 3.0f * mosaic[index + 2 * side] - mosaic[index - 4 * side]));
}

INLINE float greenOnLine(local const float * mosaic, int index, int step, uint line)
{
    const bool is_before = colourIn(line, CHANGE_REACH - 1) == GREEN, is_behind = colourIn(line, CHANGE_REACH + 1) == GREEN;
    if (is_before && is_behind)
        return 0.75f * (mosaic[index - step] + mosaic[index + step]) - 0.25f * (mosaic[index - 2 * step] + mosaic[index + 2 * step]);
    return greenBeside(mosaic, index, is_before ? -step : step);
}

INLINE int greenIndex(int2 place)
{
    return (place.y - FIRST_GREEN) * GREENS + place.x - FIRST_GREEN;
}

typedef struct
{
    float2 sums, weights; // of red - green and blue - green
} Differences;

INLINE void addDifference(Differences * found, float value, float green, float middle, float noise, uint colour, float weight)
{
    const float share = weight / (noise + fabs(green - middle));
    const float2 shares = (float2)(colour == 0 ? share : 0.0f, colour == 2 ? share : 0.0f);
    found->sums += shares * (value - green);
    found->weights += shares;
}

INLINE void addRow(Differences * found, local const float * mosaic, local const float * green, uint line, float middle, float noise, float weight,
    float beside, float behind)
{
    addDifference(found, mosaic[0], green[0], middle, noise, colourIn(line, 0), weight * behind);
    addDifference(found, mosaic[1], green[1], middle, noise, colourIn(line, 1), weight * beside);
    addDifference(found, mosaic[2], green[2], middle, noise, colourIn(line, 2), weight);
    addDifference(found, mosaic[3], green[3], middle, noise, colourIn(line, 3), weight * beside);
    addDifference(found, mosaic[4], green[4], middle, noise, colourIn(line, 4), weight * behind);
}

/// Red - green and blue - green at a place, as the mean of the known ones in 5 x 5 pixels.
INLINE float2 differencesAt(local const float * mosaic, local const float * green, local const uint * lines, int2 place, int2 phase, float share,
    float noise_scale, float noise_offset)
{
    const float2 stretched = mix((float2)(COLOUR_STRETCH, 1.0f / COLOUR_STRETCH), (float2)(1.0f / COLOUR_STRETCH, COLOUR_STRETCH), share);
    const float2 beside = exp(-stretched / (2.0f * COLOUR_SIGMA * COLOUR_SIGMA));
    const float2 behind = beside * beside * beside * beside;
    const float middle = green[greenIndex(place)];
    const float noise = SMALLEST_NOISE + SIMILAR_GREEN * sqrt(noise_scale * max(middle, 0.0f) + noise_offset);
    const int shift = 2 * ((phase.x + place.x - 2) % PERIOD), row = phase.y + place.y;
    local const float * values = mosaic + place.y * TILE + place.x - 2;
    local const float * greens = green + greenIndex(place) - 2;
    Differences found = {0.0f, 0.0f};
    addRow(&found, values - 2 * TILE, greens - 2 * GREENS, lines[(row - 2) % PERIOD] >> shift, middle, noise, behind.y, beside.x, behind.x);
    addRow(&found, values - TILE, greens - GREENS, lines[(row - 1) % PERIOD] >> shift, middle, noise, beside.y, beside.x, behind.x);
    addRow(&found, values, greens, lines[row % PERIOD] >> shift, middle, noise, 1.0f, beside.x, behind.x);
    addRow(&found, values + TILE, greens + GREENS, lines[(row + 1) % PERIOD] >> shift, middle, noise, beside.y, beside.x, behind.x);
    addRow(&found, values + 2 * TILE, greens + 2 * GREENS, lines[(row + 2) % PERIOD] >> shift, middle, noise, behind.y, beside.x, behind.x);
    return found.sums / found.weights;
}

/// The input is part of a photo or a whole one, the table starts at its first pixel. The largest multiplier is 1. The noise is that of green after its multiplier.
kernel __attribute__((reqd_work_group_size(GROUP, GROUP, 1)))
void demosaic_xtrans(read_only image2d_t input, write_only image2d_t output, uint table_0, uint table_1, uint table_2, float noise_scale, float noise_offset,
    int width, int height, float black, float white, float brightest, float red, float green, float blue, float lowest, float highest, float output_black)
{
    local float mosaic[TILE * TILE];
    local float changes[2][LINES * GREENS]; // along the rows and along the columns, later the second green
    local float line_counts[2][PERIOD * PERIOD]; // weights of the changes, which only depend on the place in the pattern
    local float counts[2][PERIOD * PERIOD];
    local float first_green[GREENS * GREENS];
    local float shares[GREENS * GREENS]; // of the green along the row
    local uint lines[2 * PERIOD]; // rows, then columns

    const uint3 table = (uint3)(table_0, table_1, table_2);
    const int worker = get_local_id(1) * GROUP + get_local_id(0);
    const int workers = GROUP * GROUP;
    const int2 origin = (int2)(get_group_id(0), get_group_id(1)) * GROUP - HALO;
    const int2 phase = (origin + 2 * PERIOD) % PERIOD;

    if (worker < 2 * PERIOD)
        lines[worker] = lineOf(table, worker % PERIOD, worker < PERIOD);
    for (int i = worker; i < TILE * TILE; i += workers)
    {
        const int2 place = (int2)(i % TILE, i / TILE);
        const int2 colour_place = (phase + place) % PERIOD;
        const uint colour = tableAt(table, colour_place.x, colour_place.y);
        const float value = read_imagef(input, SAMPLER, (int2)(repeated(origin.x + place.x, width), repeated(origin.y + place.y, height))).x;
        mosaic[i] = (min(value, brightest) - black) / (white - black) * (colour == 0 ? red : colour == 2 ? blue : green);
    }
    barrier(CLK_LOCAL_MEM_FENCE);

    for (int i = worker; i < 2 * LINES * GREENS; i += workers)
    {
        const int vertical = i / (LINES * GREENS), index = i % (LINES * GREENS);
        const int2 place = (int2)(index % GREENS + FIRST_GREEN, index / GREENS + FIRST_GREEN - CHANGE_WIDTH);
        const int2 line_phase = (place + (vertical ? phase.yx : phase)) % PERIOD;
        const uint line = lines[vertical * PERIOD + line_phase.y] >> (2 * ((line_phase.x + PERIOD - CHANGE_REACH) % PERIOD));
        const float2 change = changeAlong(mosaic, vertical ? place.x * TILE + place.y : place.y * TILE + place.x, vertical ? TILE : 1, line);
        changes[vertical][index] = change.x;
        if (index % GREENS < PERIOD && index / GREENS < PERIOD)
            line_counts[vertical][line_phase.y * PERIOD + line_phase.x] = change.y;
    }
    barrier(CLK_LOCAL_MEM_FENCE);

    if (worker < 2 * PERIOD * PERIOD)
    {
        const int index = worker % (PERIOD * PERIOD), row = index / PERIOD;
        const int4 others = ((row + (int4)(4, 5, 1, 2)) % PERIOD - row) * PERIOD;
        const int vertical = worker / (PERIOD * PERIOD);
        counts[vertical][index] = weighted(line_counts[vertical], index, others.x, others.y, others.z, others.w);
    }
    barrier(CLK_LOCAL_MEM_FENCE);

    for (int i = worker; i < GREENS * GREENS; i += workers)
    {
        const int x = i % GREENS, y = i / GREENS;
        const int2 place_phase = (phase + (int2)(x, y) + FIRST_GREEN) % PERIOD;
        const float across_rows = changeAcross(changes[0], counts[0], x, y, place_phase.x, place_phase.y);
        const float across_columns = changeAcross(changes[1], counts[1], y, x, place_phase.y, place_phase.x);
        const float share = across_columns / (across_rows + across_columns);
        shares[i] = share;
        const int index = (y + FIRST_GREEN) * TILE + x + FIRST_GREEN;
        const int2 start = (place_phase + PERIOD - CHANGE_REACH) % PERIOD;
        const uint row = lines[place_phase.y] >> (2 * start.x), column = lines[PERIOD + place_phase.x] >> (2 * start.y);
        first_green[i] = colourIn(row, CHANGE_REACH) == GREEN ? mosaic[index] :
            mix(greenOnLine(mosaic, index, TILE, column), greenOnLine(mosaic, index, 1, row), share);
    }
    barrier(CLK_LOCAL_MEM_FENCE);

    local float * second_green = changes[0];
    for (int i = worker; i < SECOND_GREENS * SECOND_GREENS; i += workers)
    {
        const int2 place = (int2)(i % SECOND_GREENS, i / SECOND_GREENS) + FIRST_SECOND_GREEN;
        const int index = greenIndex(place);
        const uint colour = colourIn(lines[(phase.y + place.y) % PERIOD], (phase.x + place.x) % PERIOD);
        float value = first_green[index];
        if (colour != GREEN)
        {
            const float2 differences = differencesAt(mosaic, first_green, lines, place, phase, shares[index], noise_scale, noise_offset);
            value = mix(value, mosaic[place.y * TILE + place.x] - (colour == 0 ? differences.x : differences.y), SECOND_GREEN_SHARE);
        }
        second_green[index] = value;
    }
    barrier(CLK_LOCAL_MEM_FENCE);

    const int2 pixel = (int2)(get_global_id(0), get_global_id(1));
    if (pixel.x >= width || pixel.y >= height)
        return;
    const int2 place = (int2)(get_local_id(0), get_local_id(1)) + HALO;
    const uint colour = colourIn(lines[(phase.y + place.y) % PERIOD], (phase.x + place.x) % PERIOD);
    const float own = mosaic[place.y * TILE + place.x], own_green = second_green[greenIndex(place)];
    const float2 others = own_green + differencesAt(mosaic, second_green, lines, place, phase, shares[greenIndex(place)], noise_scale, noise_offset);
    const float3 result = (float3)(colour == 0 ? own : others.x, own_green, colour == 2 ? own : others.y);
    write_imagef(output, pixel, (float4)(clamp(output_black + (1.0f - output_black) * result / (float3)(red, green, blue), lowest, highest), 1.0f));
}
