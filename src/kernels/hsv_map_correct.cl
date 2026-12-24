
inline float4 rgb2hsv(const float4 rgb)
{
    float4 hsv;
    hsv.z = max(rgb.x, max(rgb.y, rgb.z));

    float gap = hsv.z - min(rgb.x, min(rgb.y, rgb.z));

    if (gap > 0.0f)
    {
        if (rgb.x == hsv.z)
        {
            hsv.x = (rgb.y - rgb.z) / gap;
            if (hsv.x < 0.0f)
            {
                hsv.x += 6.0f;
            }
        }
        else if (rgb.y == hsv.z)
        {
            hsv.x = 2.0f + (rgb.z - rgb.x) / gap;
        }
        else
        {
            hsv.x = 4.0f + (rgb.x - rgb.y) / gap;
        }
        hsv.y = gap / hsv.z;
    }
    else
    {
        hsv.x = 0.0f;
        hsv.y = 0.0f;
    }
    return hsv;
}
inline float4 hsv2rgb(float4 hsv2)
{
    float4 rgb;
    rgb.w = 1.0f;
    if (hsv2.y > 0.0f)
    {

        if (hsv2.x < 0.0f)
            hsv2.x += 6.0f;

        if (hsv2.x >= 6.0f)
            hsv2.x -= 6.0f;

        int  i = (int)hsv2.x;
        float f = hsv2.x - (float)i;

        float p = hsv2.z * (1.0f - hsv2.y);

#define q	(hsv2.z * (1.0f - hsv2.y * f))
#define t	(hsv2.z * (1.0f - hsv2.y * (1.0f - f)))

        switch (i)
        {
        case 0: rgb.x = hsv2.z; rgb.y = t; rgb.z = p; break;
        case 1: rgb.x = q; rgb.y = hsv2.z; rgb.z = p; break;
        case 2: rgb.x = p; rgb.y = hsv2.z; rgb.z = t; break;
        case 3: rgb.x = p; rgb.y = q; rgb.z = hsv2.z; break;
        case 4: rgb.x = t; rgb.y = p; rgb.z = hsv2.z; break;
        case 5: rgb.x = hsv2.z; rgb.y = p; rgb.z = q; break;
        }

#undef q
#undef t
    }
    else
    {
        rgb.x = hsv2.z;
        rgb.y = hsv2.z;
        rgb.z = hsv2.z;
    }
    return rgb;
}



inline float4 hue_sat_correction(
    read_only image3d_t hue_sat_map,
    const float4  rgb)
{
    int4 sat_hue_val_scale = get_image_dim(hue_sat_map);

    float4 hsv = rgb2hsv(rgb);
    float hScale = (sat_hue_val_scale.y < 2) ? 0.0f : (sat_hue_val_scale.y * (1.0f / 6.0f));
    float sScale = (float)(sat_hue_val_scale.x - 1);
    float vScale = (float)(sat_hue_val_scale.z - 1);

    float hScaled = hsv.x * hScale;
    float sScaled = hsv.y * sScale;
    float vScaled = hsv.z * vScale;

    // Manual trilinear interpolation, mirroring RefBaselineHueSatMap (dng_reference.cpp):
    // the hue axis is cyclic (the last hue division blends with division 0), while the
    // saturation / value axes are clamped to the last cell. Hardware linear filtering
    // can't do this (address mode is per sampler, REPEAT would also wrap sat/val, and
    // many GPUs only use 8-bit filter weights), so fetch the texels with NEAREST.
    // Image layout: x = saturation, y = hue, z = value.
    const sampler_t samplerN = CLK_NORMALIZED_COORDS_FALSE |
        CLK_ADDRESS_CLAMP_TO_EDGE |
        CLK_FILTER_NEAREST;

    const int hue_div = sat_hue_val_scale.y;
    const int sat_div = sat_hue_val_scale.x;
    const int val_div = sat_hue_val_scale.z;

    int hIndex0 = (int)hScaled;
    int sIndex0 = min((int)sScaled, max(sat_div - 2, 0));
    int vIndex0 = min((int)vScaled, max(val_div - 2, 0));

    int hIndex1 = hIndex0 + 1;
    if (hIndex0 >= hue_div - 1)
    {
        hIndex0 = hue_div - 1;
        hIndex1 = 0;
    }
    const int sIndex1 = min(sIndex0 + 1, sat_div - 1);
    const int vIndex1 = min(vIndex0 + 1, val_div - 1);

    const float hFract1 = hScaled - (float)hIndex0;
    const float sFract1 = sScaled - (float)sIndex0;
    const float vFract1 = vScaled - (float)vIndex0;

    const float4 e000 = read_imagef(hue_sat_map, samplerN, (int4)(sIndex0, hIndex0, vIndex0, 0));
    const float4 e001 = read_imagef(hue_sat_map, samplerN, (int4)(sIndex1, hIndex0, vIndex0, 0));
    const float4 e010 = read_imagef(hue_sat_map, samplerN, (int4)(sIndex0, hIndex1, vIndex0, 0));
    const float4 e011 = read_imagef(hue_sat_map, samplerN, (int4)(sIndex1, hIndex1, vIndex0, 0));
    const float4 e100 = read_imagef(hue_sat_map, samplerN, (int4)(sIndex0, hIndex0, vIndex1, 0));
    const float4 e101 = read_imagef(hue_sat_map, samplerN, (int4)(sIndex1, hIndex0, vIndex1, 0));
    const float4 e110 = read_imagef(hue_sat_map, samplerN, (int4)(sIndex0, hIndex1, vIndex1, 0));
    const float4 e111 = read_imagef(hue_sat_map, samplerN, (int4)(sIndex1, hIndex1, vIndex1, 0));

    // val_div < 2 ("2.5D" table): vIndex0 == vIndex1 == 0 and vScale == 0, so vFract1 == 0.
    const float4 s0 = mix(mix(e000, e010, hFract1), mix(e100, e110, hFract1), vFract1);
    const float4 s1 = mix(mix(e001, e011, hFract1), mix(e101, e111, hFract1), vFract1);
    float4 shift_scale = mix(s0, s1, sFract1);

    shift_scale.x *= (6.0f / 360.0f);	// Convert to internal hue range.

    hsv.x += shift_scale.x;

    hsv.y = min(hsv.y * shift_scale.y, 1.0f);

    hsv.z = clamp(hsv.z * shift_scale.z, 0.0f, 1.0f);

    //v = hasTable ? decodeTable->Interpolate(vEncoded) : vEncoded;

    return hsv2rgb(hsv);
}

// The headroom is how far above white the result can be, 1 is white.
inline float exposureRamp(float x, const float white, const float black, const float min_black, const float headroom)
{
    float slope = 1.0f / (white - black);
    const float max_curve_x = 0.5f;
    const float max_curve_y = 1.0f / 16.0f;
    const float radius = min(min_black * max_curve_x,
        max_curve_y / slope);
    float q_scale = 0.0f;
    if (radius > 0.0f)
        q_scale = slope / (4.0f * radius);

    if (x <= black - radius)
        return 0.0f;

    if (x >= black + radius)
        return min((x - black) * slope, headroom);

    float y = x - (black - radius);

    return q_scale * y * y;
}


// The first white is for reading the photo, the second one for the finished colour. It is darker when the picture is
// brightened.
#define FINAL_WHITE 4
// Then the distance in pixels at which bright areas next to purple light are searched, or 0, and green of white at
// exposure 0.
#define PURPLE_STEP 8
#define UNCHANGED_GREEN 9

inline float2 convertToPreview(const global float * d_T_Sensor_Preview,
    int x, int y)
{
    const float centre_x = x + 0.5f;
    const float centre_y = y + 0.5f;
    float2 ret;
    ret.x = d_T_Sensor_Preview[0] * centre_x + d_T_Sensor_Preview[1] * centre_y + d_T_Sensor_Preview[2];
    ret.y = d_T_Sensor_Preview[3] * centre_x + d_T_Sensor_Preview[4] * centre_y + d_T_Sensor_Preview[5];
    return ret;
}

// What the picture shows as white, then 1 to keep the hue of brighter colours or 0 to clip each channel by itself. With
// the hue, a colour above white loses saturation instead of brightness, and slowly enough that no edge becomes visible.
#define FADE_TO_WHITE 4.0f
__attribute__((always_inline))
inline float4 clipToWhite(const global float * camera_white, float4 rgb)
{
    if (camera_white[3] != 0.0f)
    {
        const float3 white = vload3(0, camera_white);
        const float3 colour = rgb.xyz / white;
        const float highest = max(colour.x, max(colour.y, colour.z));
        if (highest <= 1.0f)
            return rgb;
        const float3 weights = (float3)(0.25f, 0.5f, 0.25f);
        const float brightness = dot(colour, weights);
        const float darker = brightness / highest;
        const float as_bright = brightness >= 1.0f ? 1.0f : (brightness - darker) / (1.0f - darker);
        const float neutral = min(as_bright, 1.0f - exp(FADE_TO_WHITE * (1.0f - highest)));
        rgb.xyz = mix(colour / highest, (float3)(1.0f), neutral) * white;
        return rgb;
    }
    rgb.x = min(rgb.x, camera_white[0]);
    rgb.y = min(rgb.y, camera_white[1]);
    rgb.z = min(rgb.z, camera_white[2]);
    return rgb;
}

// The average over the area of an output pixel, which can be turned by any angle. The caller chooses an image in which
// this area is less than 3 pixels wide.
inline float4 readArea(
    read_only image2d_t img,
    const global float * camera_white,
    const float2 centre,
    const float2 across,
    const float2 down)
{
    const sampler_t samplerN = CLK_NORMALIZED_COORDS_FALSE |
        CLK_ADDRESS_CLAMP_TO_EDGE |
        CLK_FILTER_NEAREST;
    const float determinant = across.x * down.y - down.x * across.y;
    const float2 to_x = (float2)(down.y, -down.x) / determinant;
    const float2 to_y = (float2)(-across.y, across.x) / determinant;
    const float2 pixel = (float2)(length(to_x), length(to_y)); // a photo pixel, measured in output pixels
    const float2 reach = 0.5f + 0.5f * pixel;
    const float2 extent = fabs(across) * reach.x + fabs(down) * reach.y;
    const int2 first = convert_int2(ceil(centre - extent - 0.5f));
    const int2 last = min(convert_int2(floor(centre + extent - 0.5f)), first + 7);

    float4 sum = 0.0f;
    float weights = 0.0f;
    for (int j = first.y; j <= last.y; ++j)
    {
        for (int i = first.x; i <= last.x; ++i)
        {
            const float2 offset = (float2)(i + 0.5f, j + 0.5f) - centre;
            // for an upright grid these are the exact shares of the photo pixel that the output pixel covers
            const float weight_x = clamp(reach.x - fabs(dot(to_x, offset)), 0.0f, min(pixel.x, 1.0f));
            const float weight_y = clamp(reach.y - fabs(dot(to_y, offset)), 0.0f, min(pixel.y, 1.0f));
            const float weight = weight_x * weight_y;
            if (weight > 0.0f)
            {
                // clipped before the average, otherwise the edges of blown-out areas become pink
                sum += weight * clipToWhite(camera_white, read_imagef(img, samplerN, (int2)(i, j)));
                weights += weight;
            }
        }
    }
    return sum / weights;
}

inline float4 cubicWeights(const float x)
{
    return 0.5f * (float4)(
        x * (x * (2.0f - x) - 1.0f),
        x * x * (3.0f * x - 5.0f) + 2.0f,
        x * (x * (4.0f - 3.0f * x) + 1.0f),
        x * x * (x - 1.0f));
}

// Catmull-Rom. A place in the middle of a pixel gives this pixel unchanged.
inline float4 readCubic(read_only image2d_t img, const global float * camera_white, const float2 place)
{
    const sampler_t samplerN = CLK_NORMALIZED_COORDS_FALSE |
        CLK_ADDRESS_CLAMP_TO_EDGE |
        CLK_FILTER_NEAREST;
    const float2 corner = floor(place - 0.5f);
    const float2 share = place - 0.5f - corner;
    const float4 across = cubicWeights(share.x);
    const float4 down = cubicWeights(share.y);
    const int2 first = convert_int2(corner) - 1;
    float4 sum = 0.0f;
    for (int j = 0; j < 4; ++j)
    {
        const int2 row = first + (int2)(0, j);
        const float4 line =
            across.x * clipToWhite(camera_white, read_imagef(img, samplerN, row)) +
            across.y * clipToWhite(camera_white, read_imagef(img, samplerN, row + (int2)(1, 0))) +
            across.z * clipToWhite(camera_white, read_imagef(img, samplerN, row + (int2)(2, 0))) +
            across.w * clipToWhite(camera_white, read_imagef(img, samplerN, row + (int2)(3, 0)));
        sum += (j == 0 ? down.x : j == 1 ? down.y : j == 2 ? down.z : down.w) * line;
    }
    return max(sum, 0.0f);
}

#define IS_MOVED 9
#define IS_BRIGHTENED 10
#define LENS 11
#define SCALE_TERMS 7

// By how much a scale is above or below 1.
__attribute__((always_inline))
inline float radialChange(const global float * terms, const float distance)
{
    float sum = 0.0f;
    for (int i = SCALE_TERMS - 1; i >= 0; --i)
        sum = sum * distance + terms[i];
    return sum;
}

// T: the matrix to the photo, then 1 when the lens moves the colours or 0, then 1 when it darkens the corners or 0. If one
// of them is 1, it goes on in pixels of the photo with:
// distortion: centre x and y, 1 / unit, terms
// fringes: centre x and y, 1 / unit, terms of red, x and y by which all of red is moved, the same for blue
// vignetting: centre x and y, 1 / unit, terms of the light that is left
__attribute__((always_inline))
inline float4 readPhoto(
    read_only image2d_t img,
    const global float * camera_white,
    const global float * T,
    int x, int y)
{
    const float2 centre = convertToPreview(T, x, y);
    const float2 across = (float2)(T[0], T[3]);
    const float2 down = (float2)(T[1], T[4]);
    const bool is_smaller = max(length(across), length(down)) >= 1.001f;
    if (T[IS_MOVED] != 0.0f)
    {
        const global float * distortion = T + LENS;
        const float2 from_middle = centre - (float2)(distortion[0], distortion[1]);
        const float change = radialChange(distortion + 3, length(from_middle) * distortion[2]);
        const float2 green = centre + from_middle * change;

        const global float * fringes = distortion + 3 + SCALE_TERMS;
        const global float * of_red = fringes + 3;
        const global float * of_blue = of_red + SCALE_TERMS + 2;
        const float2 from_centre = green - (float2)(fringes[0], fringes[1]);
        const float distance = length(from_centre) * fringes[2];
        const float2 red = green + from_centre * radialChange(of_red, distance) +
            (float2)(of_red[SCALE_TERMS], of_red[SCALE_TERMS + 1]);
        const float2 blue = green + from_centre * radialChange(of_blue, distance) +
            (float2)(of_blue[SCALE_TERMS], of_blue[SCALE_TERMS + 1]);
        if (is_smaller)
        {
            const float2 wide = across * (1.0f + change);
            const float2 high = down * (1.0f + change);
            return (float4)(
                readArea(img, camera_white, red, wide, high).x,
                readArea(img, camera_white, green, wide, high).y,
                readArea(img, camera_white, blue, wide, high).z,
                1.0f);
        }
        return (float4)(
            readCubic(img, camera_white, red).x,
            readCubic(img, camera_white, green).y,
            readCubic(img, camera_white, blue).z,
            1.0f);
    }
    if (is_smaller)
        return readArea(img, camera_white, centre, across, down);

    const sampler_t samplerA = CLK_NORMALIZED_COORDS_FALSE |
        CLK_ADDRESS_CLAMP_TO_EDGE |
        CLK_FILTER_LINEAR;
    return read_imagef(img, samplerA, centre);
}

__attribute__((always_inline))
inline float2 placeOfGreen(const global float * T, int x, int y)
{
    const float2 centre = convertToPreview(T, x, y);
    if (T[IS_MOVED] == 0.0f)
        return centre;
    const global float * distortion = T + LENS;
    const float2 from_middle = centre - (float2)(distortion[0], distortion[1]);
    return centre + from_middle * radialChange(distortion + 3, length(from_middle) * distortion[2]);
}

// Lenses put purple light next to very bright areas. It is taken away where the same purple is not found on the other side,
// a few pixels further from the bright area.
__attribute__((always_inline))
inline float4 readWithoutPurple(
    read_only image2d_t img,
    const global float * camera_white,
    const global float * T,
    int x, int y)
{
    const float4 rgb = readPhoto(img, camera_white, T, x, y);
    const float step = camera_white[PURPLE_STEP];
    if (step == 0.0f)
        return rgb;
    const float3 white = vload3(0, camera_white);
    const float3 colour = rgb.xyz / white;
    const float purple = min(colour.x, colour.z) - colour.y;
    if (purple <= 0.02f * colour.y)
        return rgb;

    const sampler_t samplerA = CLK_NORMALIZED_COORDS_FALSE |
        CLK_ADDRESS_CLAMP_TO_EDGE |
        CLK_FILTER_LINEAR;
    const float2 centre = placeOfGreen(T, x, y);
    float share = 0.0f;
    float2 to_bright = 0.0f;
    for (int i = 0; i < 8; ++i)
    {
        const float2 direction = (float2)(cospi(0.25f * i), sinpi(0.25f * i));
        for (int ring = 1; ring <= 3; ++ring)
        {
            const float green = read_imagef(img, samplerA, centre + direction * (step * ring)).y / camera_white[UNCHANGED_GREEN];
            const float bright = smoothstep(0.7f, 1.0f, green) * (ring == 3 ? 0.6f : 1.0f);
            share = max(share, bright);
            to_bright += bright * direction;
        }
    }
    if (share == 0.0f)
        return rgb;
    const float2 away = to_bright / max(length(to_bright), 1e-3f) * (-4.0f * step);
    const float3 behind = clipToWhite(camera_white, read_imagef(img, samplerA, centre + away)).xyz / white;
    const float usual = max(min(behind.x, behind.z) - behind.y, 0.0f) / max(behind.y, 1e-3f) *
        smoothstep(0.1f, 0.5f, behind.y / max(colour.y, 1e-3f));
    share *= smoothstep(0.02f, 0.15f, purple / max(colour.y, 1e-3f) - usual);
    const float grey = colour.y + 0.35f * max(purple - usual * colour.y, 0.0f);
    const float highest = grey + usual * colour.y;
    const float3 repaired = (float3)(min(colour.x, highest), grey, min(colour.z, highest));
    return (float4)(mix(colour, repaired, share) * white, rgb.w);
}

// light_base holds two numbers for each place of the photo, from which the smooth brightness of the area around is
// calculated, see light_base.cl. The numbers for it: 1 when it is used or 0, its size per pixel of the photo, the weights
// of red, green and blue, and the factor to the brightness before the exposure.
#define BASE_SCALE 1
#define BASE_WEIGHTS 2
#define BASE_BRIGHTNESS 5
__attribute__((always_inline))
inline float readBase(read_only image2d_t light_base, const global float * base, const float2 place, const float3 rgb)
{
    const sampler_t samplerN = CLK_NORMALIZED_COORDS_FALSE |
        CLK_ADDRESS_CLAMP_TO_EDGE |
        CLK_FILTER_NEAREST;
    const float2 cell = place * base[BASE_SCALE] - 0.5f;
    const float2 first = floor(cell);
    const float2 share = cell - first;
    const int2 corner = convert_int2(first);
    const float2 line = mix(
        mix(read_imagef(light_base, samplerN, corner).xy, read_imagef(light_base, samplerN, corner + (int2)(1, 0)).xy, share.x),
        mix(read_imagef(light_base, samplerN, corner + (int2)(0, 1)).xy, read_imagef(light_base, samplerN, corner + (int2)(1, 1)).xy, share.x),
        share.y);
    const float root = max(line.x * sqrt(max(dot(rgb, vload3(0, base + BASE_WEIGHTS)), 0.0f)) + line.y, 0.0f);
    return root * root * base[BASE_BRIGHTNESS];
}

// Never darker, so blown-out areas stay white. The last number is the brightness of the area around, or 1.
__attribute__((always_inline))
inline float4 readCorrected(
    read_only image2d_t img,
    const global float * camera_white,
    const global float * T,
    read_only image2d_t light_base,
    const global float * base,
    int x, int y)
{
    float4 rgb = readWithoutPurple(img, camera_white, T, x, y);
    rgb.w = base[0] == 0.0f ? 1.0f : readBase(light_base, base, placeOfGreen(T, x, y), rgb.xyz);
    if (T[IS_BRIGHTENED] != 0.0f)
    {
        const global float * vignetting = T + LENS + 3 + SCALE_TERMS + 3 + 2 * (SCALE_TERMS + 2);
        const float distance = length(placeOfGreen(T, x, y) - (float2)(vignetting[0], vignetting[1])) * vignetting[2];
        const float gain = max(1.0f / (1.0f + radialChange(vignetting + 3, distance)), 1.0f);
        rgb.xyz *= gain;
        if (base[0] != 0.0f)
            rgb.w *= gain;
    }
    return rgb;
}

kernel
void half_size_kernel(
    read_only image2d_t img,
    write_only image2d_t img_out,
    global const float * camera_white,
    int first_x,
    int first_y)
{
    const int2 position = (int2)(first_x + (int)get_global_id(0), first_y + (int)get_global_id(1));
    const int2 img_dim = get_image_dim(img_out);
    if (position.x >= img_dim.x || position.y >= img_dim.y)
        return;
    const sampler_t samplerN = CLK_NORMALIZED_COORDS_FALSE |
        CLK_ADDRESS_CLAMP_TO_EDGE |
        CLK_FILTER_NEAREST;
    float4 sum = 0.0f;
    for (int k = 0; k < 4; ++k)
        sum += clipToWhite(camera_white, read_imagef(img, samplerN, position * 2 + (int2)(k % 2, k / 2)));
    write_imagef(img_out, position, 0.25f * sum);
}

// The matrix contains the white balance, so a channel is blown out above its value for white, not above 1.
__attribute__((always_inline))
inline float4 toProPhoto(const global float * T_RGB_cam, const global float * camera_white, float4 rgb)
{
    rgb = clipToWhite(camera_white + FINAL_WHITE, rgb);
    return (float4)(
        clamp((T_RGB_cam[0] * rgb.x + T_RGB_cam[1] * rgb.y + T_RGB_cam[2] * rgb.z), 0.0f, 1.0f),
        clamp((T_RGB_cam[3] * rgb.x + T_RGB_cam[4] * rgb.y + T_RGB_cam[5] * rgb.z), 0.0f, 1.0f),
        clamp((T_RGB_cam[6] * rgb.x + T_RGB_cam[7] * rgb.y + T_RGB_cam[8] * rgb.z), 0.0f, 1.0f),
        1.0f);
}

kernel
void hue_sat_correction_kernel(
    read_only image2d_t img,
    write_only image2d_t img_out,
    //camera linear rgb to adobe pro rgb matrix
    global const float * T_RGB_cam,
    global const float * camera_white,
    global const float * d_T_Sensor_Preview,
    int first_row, //of the output, img_out holds only a strip of it
    read_only image2d_t light_base, //with its numbers, see readBase
    global const float * base,
    float headroom, //how far above white the output can be
    //hue sat map params
    read_only image3d_t hue_sat_map,
    //exposure curve params
    float white,
    float black,
    float min_black,
    //look table params
    read_only image3d_t look_table)
{
    int i = get_global_id(0);
    int j = get_global_id(1);

    int2 img_dim = get_image_dim(img_out);
    if (i < img_dim.x && j < img_dim.y)
    {
        float4 rgb = readCorrected(img, camera_white, d_T_Sensor_Preview, light_base, base, i, j + first_row);
        const float around = base[0] == 0.0f ? 1.0f : exposureRamp(rgb.w, white, black, min_black, headroom);
        rgb = toProPhoto(T_RGB_cam, camera_white, rgb);

        //hue sat correction
        rgb = hue_sat_correction(hue_sat_map, rgb);

        //exposure curv
        rgb.x = exposureRamp(rgb.x, white, black, min_black, headroom);
        rgb.y = exposureRamp(rgb.y, white, black, min_black, headroom);
        rgb.z = exposureRamp(rgb.z, white, black, min_black, headroom);
    
        //look table
        const float brighter = max(max(rgb.x, max(rgb.y, rgb.z)), 1.0f);
        rgb = hue_sat_correction(look_table, rgb / brighter) * brighter;
        write_imagef(img_out, (int2)(i, j), (float4)(clamp(rgb.xyz, 0.0f, headroom), around));
    }
}

kernel
void hue_sat_map_lt_kernel(
    read_only image2d_t img,
    write_only image2d_t img_out,
    //camera linear rgb to adobe pro rgb matrix
    global const float * T_RGB_cam,
    global const float * camera_white,
    global const float * d_T_Sensor_Preview,
    int first_row, //of the output, img_out holds only a strip of it
    read_only image2d_t light_base, //with its numbers, see readBase
    global const float * base,
    float headroom, //how far above white the output can be
    //exposure curve params
    float white,
    float black,
    float min_black,
    //look table params
    read_only image3d_t look_table)
{
    int i = get_global_id(0);
    int j = get_global_id(1);

    int2 img_dim = get_image_dim(img_out);
    if (i < img_dim.x && j < img_dim.y)
    {
        float4 rgb = readCorrected(img, camera_white, d_T_Sensor_Preview, light_base, base, i, j + first_row);
        const float around = base[0] == 0.0f ? 1.0f : exposureRamp(rgb.w, white, black, min_black, headroom);

        rgb = toProPhoto(T_RGB_cam, camera_white, rgb);

        //exposure curv
        rgb.x = exposureRamp(rgb.x, white, black, min_black, headroom);
        rgb.y = exposureRamp(rgb.y, white, black, min_black, headroom);
        rgb.z = exposureRamp(rgb.z, white, black, min_black, headroom);

        //look table
        const float brighter = max(max(rgb.x, max(rgb.y, rgb.z)), 1.0f);
        rgb = hue_sat_correction(look_table, rgb / brighter) * brighter;

        write_imagef(img_out, (int2)(i, j), (float4)(clamp(rgb.xyz, 0.0f, headroom), around));
    }
}

kernel
void hue_sat_map_kernel(
    read_only image2d_t img,
    write_only image2d_t img_out,
    //camera linear rgb to adobe pro rgb matrix
    global const float * T_RGB_cam,
    global const float * camera_white,
    global const float * d_T_Sensor_Preview,
    int first_row, //of the output, img_out holds only a strip of it
    read_only image2d_t light_base, //with its numbers, see readBase
    global const float * base,
    float headroom, //how far above white the output can be
    //hue sat map params
    read_only image3d_t hue_sat_map,
    //exposure curve params
    float white,
    float black,
    float min_black)
{
    int i = get_global_id(0);
    int j = get_global_id(1);
    
    int2 img_dim = get_image_dim(img_out);
    if (i < img_dim.x && j < img_dim.y)
    {
        float4 rgb = readCorrected(img, camera_white, d_T_Sensor_Preview, light_base, base, i, j + first_row);
        const float around = base[0] == 0.0f ? 1.0f : exposureRamp(rgb.w, white, black, min_black, headroom);
        rgb = toProPhoto(T_RGB_cam, camera_white, rgb);
    
        //hue sat correction
        rgb = hue_sat_correction(hue_sat_map, rgb);
    
        //exposure curv
        rgb.x = exposureRamp(rgb.x, white, black, min_black, headroom);
        rgb.y = exposureRamp(rgb.y, white, black, min_black, headroom);
        rgb.z = exposureRamp(rgb.z, white, black, min_black, headroom);
    
        write_imagef(img_out, (int2)(i, j), (float4)(clamp(rgb.xyz, 0.0f, headroom), around));
    }

}

kernel
void rgb_exposure_ramp_kernel(
    read_only image2d_t img,
    write_only image2d_t img_out,
    //camera linear rgb to adobe pro rgb matrix
    global const float * T_RGB_cam,
    global const float * camera_white,
    global const float * d_T_Sensor_Preview,
    int first_row, //of the output, img_out holds only a strip of it
    read_only image2d_t light_base, //with its numbers, see readBase
    global const float * base,
    float headroom, //how far above white the output can be
    //exposure curve params
    float white,
    float black,
    float min_black
    )
{
    int i = get_global_id(0);
    int j = get_global_id(1);

    int2 img_dim = get_image_dim(img_out);
    if (i < img_dim.x && j < img_dim.y)
    {
        float4 rgb = readCorrected(img, camera_white, d_T_Sensor_Preview, light_base, base, i, j + first_row);
        const float around = base[0] == 0.0f ? 1.0f : exposureRamp(rgb.w, white, black, min_black, headroom);

        rgb = toProPhoto(T_RGB_cam, camera_white, rgb);

        //exposure curv
        rgb.x = exposureRamp(rgb.x, white, black, min_black, headroom);
        rgb.y = exposureRamp(rgb.y, white, black, min_black, headroom);
        rgb.z = exposureRamp(rgb.z, white, black, min_black, headroom);

        write_imagef(img_out, (int2)(i, j), (float4)(clamp(rgb.xyz, 0.0f, headroom), around));
    }
    
}


