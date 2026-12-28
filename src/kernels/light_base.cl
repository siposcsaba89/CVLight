// The smooth brightness around each place, for highlights and shadows: a guided filter of the square root of the brightness
// in a small image of the whole photo. The result is two numbers for each cell. The first one, times the root of a pixel,
// plus the second one is the root of the brightness of the area. Edges stay, so there is no bright rim along them.
constant sampler_t SAMPLER = CLK_NORMALIZED_COORDS_FALSE | CLK_ADDRESS_CLAMP_TO_EDGE | CLK_FILTER_NEAREST;
#define RADIUS 8

/// The mean and the mean square of the root in each cell. Black is what the photo stores for it. A root has no negative values. Each weighted channel is limited to the limit times its weight.
kernel void light_base_reduce(read_only image2d_t photo, write_only image2d_t output, float red, float green, float blue,
    float limit, float black, int cell)
{
    const int2 place = (int2)(get_global_id(0), get_global_id(1));
    const int2 size = get_image_dim(output);
    if (place.x >= size.x || place.y >= size.y)
        return;
    const int2 first = place * cell;
    const int2 last = min(first + cell, get_image_dim(photo));
    const float3 weights = (float3)(red, green, blue);
    const float3 highest = limit * (float3)(0.25f, 0.5f, 0.25f);
    float2 sum = 0.0f;
    for (int y = first.y; y < last.y; ++y)
    {
        for (int x = first.x; x < last.x; ++x)
        {
            const float3 parts = min((read_imagef(photo, SAMPLER, (int2)(x, y)).xyz - black) / (1.0f - black) * weights, highest);
            const float brightness = max(parts.x + parts.y + parts.z, 0.0f);
            sum += (float2)(sqrt(brightness), brightness);
        }
    }
    const int2 count = last - first;
    write_imagef(output, place, (float4)(sum / (float)(count.x * count.y), 0.0f, 0.0f));
}

/// A triangle, which is two averages over 2 * RADIUS + 1 cells after each other.
kernel void light_base_smooth(read_only image2d_t input, write_only image2d_t output, int across, int down)
{
    const int2 place = (int2)(get_global_id(0), get_global_id(1));
    const int2 size = get_image_dim(output);
    if (place.x >= size.x || place.y >= size.y)
        return;
    const int side = 2 * RADIUS + 1;
    float2 sum = 0.0f;
    for (int i = 1 - side; i < side; ++i)
        sum += (float)(side - (int)abs(i)) * read_imagef(input, SAMPLER, place + i * (int2)(across, down)).xy;
    write_imagef(output, place, (float4)(sum / (float)(side * side), 0.0f, 0.0f));
}

/// Areas whose root varies less count as flat.
kernel void light_base_line(read_only image2d_t input, write_only image2d_t output, float smallest_variance)
{
    const int2 place = (int2)(get_global_id(0), get_global_id(1));
    const int2 size = get_image_dim(output);
    if (place.x >= size.x || place.y >= size.y)
        return;
    const float2 means = read_imagef(input, SAMPLER, place).xy;
    const float variance = max(means.y - means.x * means.x, 0.0f);
    const float slope = variance / (variance + smallest_variance);
    write_imagef(output, place, (float4)(slope, means.x * (1.0f - slope), 0.0f, 0.0f));
}
