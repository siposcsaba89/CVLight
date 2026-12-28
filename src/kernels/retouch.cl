// Repairs small round spots of a photo with an area beside them. The difference between both along the border of the spot is
// continued into the spot as a harmonic polynomial of the second degree, in the square root of the light. This is a smooth
// solution of the equation of Poisson image editing (Perez, Gangnet, Blake 2003) that needs no iterations over the pixels.
constant sampler_t SAMPLER = CLK_NORMALIZED_COORDS_FALSE | CLK_ADDRESS_CLAMP_TO_EDGE | CLK_FILTER_NEAREST;
#define SECTORS 64
#define ANGLES 4
#define RINGS 8
#define TERMS 5
#define FITS 3
#define TURN 6.28318530718f
#define HALF_TURN 3.14159265359f

inline uint2 pack(float4 colour)
{
    const uint4 whole = convert_uint4(colour * 65535.0f + 0.5f);
    return whole.xz | (whole.yw << 16);
}

inline float4 unpack(uint2 packed)
{
    return (float4)((float)(packed.x & 0xffffu), (float)(packed.x >> 16), (float)(packed.y & 0xffffu), (float)(packed.y >> 16)) / 65535.0f;
}

/// Values below black get the negative root, so that the mean of noise stays. Black is what the photo stores for black.
inline float3 root(float4 stored, float black)
{
    const float3 colour = (stored.xyz - black) / (1.0f - black);
    return sign(colour) * sqrt(fabs(colour));
}

inline void fillTerms(float x, float y, float * terms)
{
    terms[0] = 1.0f;
    terms[1] = x;
    terms[2] = y;
    terms[3] = x * x - y * y;
    terms[4] = 2.0f * x * y;
}

kernel void retouch_save(read_only image2d_t photo, global uint2 * saved, int left, int top, int width, int height)
{
    const int2 place = (int2)(get_global_id(0), get_global_id(1));
    if (place.x >= width || place.y >= height)
        return;
    saved[place.y * width + place.x] = pack(read_imagef(photo, SAMPLER, place + (int2)(left, top)));
}

kernel void retouch_load(global const uint2 * saved, write_only image2d_t photo, int left, int top, int width, int height)
{
    const int2 place = (int2)(get_global_id(0), get_global_id(1));
    if (place.x >= width || place.y >= height)
        return;
    write_imagef(photo, place + (int2)(left, top), unpack(saved[place.y * width + place.x]));
}

inline bool isUsable(int2 pixel, int2 size, global const float4 * spots, int first, int last)
{
    if (pixel.x < 0 || pixel.y < 0 || pixel.x >= size.x || pixel.y >= size.y)
        return false;
    for (int i = first; i < last; ++i)
    {
        const float2 away = (float2)((float)pixel.x + 0.5f, (float)pixel.y + 0.5f) - spots[i].xy;
        if (dot(away, away) < spots[i].z * spots[i].z)
            return false;
    }
    return true;
}

/// The mean difference in each sector of the ring around the spot, and how many samples it has. Spots from the next one to the
/// last one are not repaired yet, so they are left out.
kernel void retouch_border(read_only image2d_t photo, global const float4 * spots, global float4 * border, int current, int last,
    int across, int down, float inner, float outer, float black)
{
    const int sector = get_global_id(0);
    if (sector >= SECTORS)
        return;
    const int2 size = get_image_dim(photo);
    const int2 offset = (int2)(across, down);
    const float2 centre = spots[current].xy;
    float3 sum = 0.0f;
    int count = 0;
    for (int i = 0; i < ANGLES * RINGS; ++i)
    {
        const float angle = TURN * ((float)sector + ((float)(i % ANGLES) + 0.5f) / (float)ANGLES) / (float)SECTORS - HALF_TURN;
        const float radius = inner + (outer - inner) * ((float)(i / ANGLES) + 0.5f) / (float)RINGS;
        const int2 pixel = convert_int2(floor(centre + radius * (float2)(native_cos(angle), native_sin(angle))));
        if (!isUsable(pixel, size, spots, current + 1, last) || !isUsable(pixel + offset, size, spots, current + 1, last))
            continue;
        sum += root(read_imagef(photo, SAMPLER, pixel), black) - root(read_imagef(photo, SAMPLER, pixel + offset), black);
        ++count;
    }
    border[sector] = (float4)(count > 0 ? sum / (float)count : (float3)(0.0f), (float)count);
}

/// Least squares over the sectors. Sectors that do not fit, such as those with an edge, count less in the second and third try.
kernel void retouch_fit(global const float4 * border, global float4 * result)
{
    if (get_global_id(0) != 0)
        return;
    float3 solution[TERMS];
    for (int i = 0; i < TERMS; ++i)
        solution[i] = 0.0f;
    float limit = 0.0f;
    for (int fit = 0; fit < FITS; ++fit)
    {
        float matrix[TERMS * TERMS];
        float3 right[TERMS];
        for (int i = 0; i < TERMS * TERMS; ++i)
            matrix[i] = 0.0f;
        for (int i = 0; i < TERMS; ++i)
            right[i] = 0.0f;
        float total = 0.0f, error = 0.0f;
        for (int sector = 0; sector < SECTORS; ++sector)
        {
            const float4 value = border[sector];
            const float angle = TURN * ((float)sector + 0.5f) / (float)SECTORS - HALF_TURN;
            float terms[TERMS];
            fillTerms(native_cos(angle), native_sin(angle), terms);
            float3 rest = value.xyz;
            for (int i = 0; i < TERMS; ++i)
                rest -= terms[i] * solution[i];
            const float weight = value.w * (fit == 0 ? 1.0f : limit / (limit + dot(rest, rest)));
            total += weight;
            for (int i = 0; i < TERMS; ++i)
            {
                right[i] += weight * terms[i] * value.xyz;
                for (int k = 0; k < TERMS; ++k)
                    matrix[i * TERMS + k] += weight * terms[i] * terms[k];
            }
        }
        if (total <= 0.0f)
            break;
        // A part of the ring can be missing, then the higher terms must not grow
        for (int i = 0; i < TERMS; ++i)
            matrix[i * TERMS + i] += total * (i == 0 ? 0.00001f : i < 3 ? 0.0025f : 0.01f);
        for (int i = 0; i < TERMS; ++i)
        {
            for (int k = i + 1; k < TERMS; ++k)
            {
                const float factor = matrix[k * TERMS + i] / matrix[i * TERMS + i];
                for (int j = i; j < TERMS; ++j)
                    matrix[k * TERMS + j] -= factor * matrix[i * TERMS + j];
                right[k] -= factor * right[i];
            }
        }
        for (int i = TERMS - 1; i >= 0; --i)
        {
            float3 value = right[i];
            for (int k = i + 1; k < TERMS; ++k)
                value -= matrix[i * TERMS + k] * solution[k];
            solution[i] = value / matrix[i * TERMS + i];
        }
        float count = 0.0f;
        for (int sector = 0; sector < SECTORS; ++sector)
        {
            const float4 value = border[sector];
            const float angle = TURN * ((float)sector + 0.5f) / (float)SECTORS - HALF_TURN;
            float terms[TERMS];
            fillTerms(native_cos(angle), native_sin(angle), terms);
            float3 rest = value.xyz;
            for (int i = 0; i < TERMS; ++i)
                rest -= terms[i] * solution[i];
            error += value.w * dot(rest, rest);
            count += value.w;
        }
        limit = error / count + 0.0000001f;
    }
    for (int i = 0; i < TERMS; ++i)
        result[i] = (float4)(solution[i], 0.0f);
}

/// Writes the repaired pixels of the box. Those that the spot does not reach stay exactly as they are.
kernel void retouch_patch(read_only image2d_t photo, global const float4 * correction, global uint2 * output, int left, int top,
    int width, int height, int across, int down, float centre_x, float centre_y, float radius, float reach, float ring, float black)
{
    const int2 place = (int2)(get_global_id(0), get_global_id(1));
    if (place.x >= width || place.y >= height)
        return;
    const int2 pixel = place + (int2)(left, top);
    const float4 old = read_imagef(photo, SAMPLER, pixel);
    const float2 away = (float2)((float)pixel.x + 0.5f - centre_x, (float)pixel.y + 0.5f - centre_y);
    const float distance_to_centre = length(away);
    float4 result = old;
    if (distance_to_centre < reach)
    {
        float terms[TERMS];
        fillTerms(away.x / ring, away.y / ring, terms);
        const float4 source = read_imagef(photo, SAMPLER, pixel + (int2)(across, down));
        float3 value = root(source, black);
        for (int i = 0; i < TERMS; ++i)
            value += terms[i] * correction[i].xyz;
        const float share = clamp((distance_to_centre - radius) / (reach - radius), 0.0f, 1.0f);
        const float weight = 1.0f - share * share * (3.0f - 2.0f * share);
        const float4 repaired = (float4)(black + (1.0f - black) * value * fabs(value), source.w);
        result = clamp(mix(old, repaired, weight), 0.0f, 1.0f);
    }
    output[place.y * width + place.x] = pack(result);
}
