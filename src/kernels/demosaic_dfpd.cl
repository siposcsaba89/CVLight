
//        case cw::ImageFormat::Layout::BAYER_BGGR:
//            first_red_x = 1;
//            first_red_y = 1;
//            pattern = 3;
//            break;
//        case cw::ImageFormat::Layout::BAYER_GBRG:
//            first_red_x = 0;
//            first_red_y = 1;
//            pattern = 2;
//            break;
//        case cw::ImageFormat::Layout::BAYER_GRBG:
//            first_red_x = 1;
//            first_red_y = 0;
//            pattern = 1;
//            break;
//        case cw::ImageFormat::Layout::BAYER_RGGB:
//            first_red_x = 0;
//            first_red_y = 0;
//            pattern = 0;

inline bool isRed(int j, int i, int pattern)
{
    return ((j + (pattern / 2)) & 1) == 0 && ((i + (pattern & 1)) & 1) == 0;
}
inline bool isGreenRed(int j, int i, int pattern)
{
    return ((i + (pattern & 1)) & 1) == 1 && ((j + (pattern / 2)) & 1) == 0;
}

inline bool isGreenBlue(int j, int i, int pattern)
{
    return ((i + (pattern & 1)) & 1) == 0 && ((j + (pattern / 2)) & 1) == 1;
}


inline bool isBlue(int j, int i, int pattern)
{
    return ((j + (pattern / 2)) & 1) == 1 && ((i + (pattern & 1)) & 1) == 1;
}

typedef ushort uint16_t;
typedef uchar uint8_t;

//calculage G_h, G_v, D_h, D_v
inline void interpolateGreen(local const ushort * bayer, int pattern,
    local ushort * G_h,local  ushort * G_v,local  ushort * D_h,local  ushort * D_v, int j, int i,
    int s_w)
{
    const float green_filter[] = { -0.25f, 0.5f, 0.5f, 0.5f, -0.25f };

    //RGRGRG.. row
    if (isRed(j, i, pattern) || isBlue(j, i, pattern))
    {
        float green_val =
            green_filter[0] * bayer[j*s_w + i - 2] +
            green_filter[1] * bayer[j*s_w + i - 1] +
            green_filter[2] * bayer[j*s_w + i - 0] +
            green_filter[3] * bayer[j*s_w + i + 1] +
            green_filter[4] * bayer[j*s_w + i + 2];
        float G_hh = clamp(green_val, 0.0f, 65535.0f);
        green_val =
            green_filter[0] * bayer[j*s_w + i - 2 + 2] +
            green_filter[1] * bayer[j*s_w + i - 1 + 2] +
            green_filter[2] * bayer[j*s_w + i - 0 + 2] +
            green_filter[3] * bayer[j*s_w + i + 1 + 2] +
            green_filter[4] * bayer[j*s_w + i + 2 + 2];
        float G_h_2 = clamp(green_val, 0.0f, 65535.0f);
        green_val =
            green_filter[0] * bayer[(j - 2)*s_w + i] +
            green_filter[1] * bayer[(j - 1)*s_w + i] +
            green_filter[2] * bayer[(j - 0)*s_w + i] +
            green_filter[3] * bayer[(j + 1)*s_w + i] +
            green_filter[4] * bayer[(j + 2)*s_w + i];
        float G_vv = clamp(green_val, 0.0f, 65535.0f);
        green_val =
            green_filter[0] * bayer[(j - 2 + 2)*s_w + i] +
            green_filter[1] * bayer[(j - 1 + 2)*s_w + i] +
            green_filter[2] * bayer[(j - 0 + 2)*s_w + i] +
            green_filter[3] * bayer[(j + 1 + 2)*s_w + i] +
            green_filter[4] * bayer[(j + 2 + 2)*s_w + i];
        float G_v_2 = clamp(green_val, 0.0f, 65535.0f);

        D_h[j*s_w + i - 0] = fabs((bayer[j*s_w + i - 0] - G_hh) - (bayer[j*s_w + i + 2] - G_h_2));
        D_v[j*s_w + i - 0] = fabs((bayer[j*s_w + i - 0] - G_vv) - (bayer[(j + 2)*s_w + i] - G_v_2));

        G_h[j*s_w + i - 0] = G_hh;
        G_v[j*s_w + i - 0] = G_vv;
        //__syncthreads();
        //if (threadIdx.x >= 2 && )
        //mask = () >=
        //    ();
        //D_v = C_v - float(C_v.at<float>(j + 2, i)));
    }
    //GRGRGRGR .. row
    else //if (isGreenRed(j, i) || isGreenBlue(j, i))
    {
        ushort g = bayer[j*s_w + i - 0];
        G_h[j*s_w + i - 0] = g;
        G_v[j*s_w + i - 0] = g;
        D_h[j*s_w + i - 0] = 0;
        D_v[j*s_w + i - 0] = 0;
    }
}

inline void calculateMaskAndGreenCh(local const ushort * bayer, int pattern,
    local ushort * G_h, local ushort * G_v, local ushort * D_h, local ushort * D_v, int j, int i,
    int s_w)
{
    if (isRed(j, i, pattern) || isBlue(j, i, pattern))
    {
        float d_h = D_h[i - 2 + (j - 2) * s_w] + D_h[i - 0 + (j - 2) * s_w] +
            D_h[i - 1 + (j - 1) * s_w] +
            3.0f * D_h[i - 2 + (j - 0) * s_w] + 3 * D_h[i - 0 + (j - 0) * s_w] +
            D_h[i - 1 + (j + 1) * s_w] +
            D_h[i - 2 + (j + 2) * s_w] + D_h[i - 0 + (j + 2) * s_w];

        float d_v = D_v[i - 2 + (j - 2) * s_w] + 3 * D_v[i - 0 + (j - 2) * s_w] + D_v[i + 2 + (j - 2) * s_w] +
            D_v[i - 1 + (j - 1) * s_w] + D_v[i + 1 + (j - 1) * s_w] +
            D_v[i - 2 + (j - 0) * s_w] + 3.0f * D_v[i - 0 + (j - 0) * s_w] + D_v[i + 2 + (j - 0) * s_w];
        float mask = (d_v >= d_h);
        if (mask > 0)
        {
            G_v[i - 0 + (j - 0) * s_w] = G_h[i - 0 + (j - 0) * s_w];
        }
        G_h[i - 0 + (j - 0) * s_w] = mask;
    }
}

inline void calculateRedBlueOnGreenCh(local const ushort * bayer, int pattern,
    local ushort * G, local ushort * R, local ushort * B, int j, int i,
    int s_w)
{

    float g = 0, r = 0, b = 0;
    g = G[j * s_w + i];
    r = g + (bayer[j*s_w + i - 1] + bayer[j*s_w + i + 1])*0.5f -
        (G[j*s_w + i - 1] + G[j*s_w + i + 1])*0.5f;
    b = g + (bayer[(j - 1)*s_w + i] + bayer[(j + 1)*s_w + i])*0.5f -
        (G[(j - 1)*s_w + i] + G[(j + 1)*s_w + i])*0.5f;

    if (isGreenRed(j, i, pattern))
    {
        R[j * s_w + i] = clamp(r, 0.0f, 65535.0f);
        B[j * s_w + i] = clamp(b, 0.0f, 65535.0f);
    }
    else if (isGreenBlue(j, i, pattern))
    {
        B[j * s_w + i] = clamp(r, 0.0f, 65535.0f);
        R[j * s_w + i] = clamp(b, 0.0f, 65535.0f);
    }
}

inline void calculateRedBlueOnRedBlueCh(local const ushort * bayer, int pattern,
    local ushort * mask,
    local ushort * R,local  ushort * B, int j, int i,
    int s_w)
{
    //g = G.at<uint8_t>(j, i);
    if (isBlue(j, i, pattern))
    {
        float r = 0, b = bayer[j * s_w + i];
        if (mask[j * s_w + i] > 0)
        {
            r = b + (R[j*s_w + i - 1] + R[j*s_w + i + 1]) / 2.f -
                (B[j*s_w + i - 1] + B[j*s_w + i + 1]) / 2.f;
        }
        else
        {
            r = b + (R[(j - 1)*s_w + i] + R[(j + 1)*s_w + i]) / 2.f -
                (B[(j - 1)*s_w + i] + B[(j + 1)*s_w + i]) / 2.f;
        }
        R[j * s_w + i] = clamp(r, 0.0f, 65535.0f);
        B[j * s_w + i] = b;

    }
    else if (isRed(j, i, pattern))
    {
        float r = bayer[j * s_w + i], b = 0;
        if (mask[j * s_w + i])
        {
            b = r + (B[j*s_w + i - 1] + B[j*s_w + i + 1]) / 2.f -
                (R[j*s_w + i - 1] + R[j*s_w + i + 1]) / 2.f;
        }
        else
        {
            b = r + (B[(j - 1)*s_w + i] + B[(j + 1)*s_w + i]) / 2.f -
                (R[(j - 1)*s_w + i] + R[(j + 1)*s_w + i]) / 2.f;
        }
        R[j * s_w + i] = r;
        B[j * s_w + i] = clamp(b, 0.0f, 65535.0f);
    }
}
#define THREADS_PER_BLOCK 16
inline void loadDataFromBuffer(local ushort * bayer, global const uint16_t * bayer_in,
    const int jj, const int ii, const int w, const int h, const int s_w)
{
    //if (threadIdx.x < 5)
    //loading overlapped image
    int loc_id_x = get_local_id(0);
    int loc_id_y = get_local_id(1);

    if (jj >= 4 && ii >= 4 && (jj - 4) < h && (ii - 4) < w) // loading 16 x 16 uper left coorner
    {
        bayer[loc_id_x + loc_id_y * (s_w)] = bayer_in[(jj - 4) * w + (ii - 4)];
    }
    if (loc_id_x < 8 && jj >= 4 && (jj - 4) < h && (ii - 4 + THREADS_PER_BLOCK) < w) // loading 16 * 8 upper right corner
    {
        bayer[(loc_id_x + THREADS_PER_BLOCK) + loc_id_y * (s_w)] = bayer_in[(jj - 4) * w + (ii - 4 + THREADS_PER_BLOCK)];
    }
    if (loc_id_y < 8 && ii >= 4 && (ii - 4) < w && (jj - 4 + THREADS_PER_BLOCK) < h) // loading 8 * 16 lower left corner
    {
        bayer[loc_id_x + (loc_id_y + THREADS_PER_BLOCK) * (s_w)] = bayer_in[(jj - 4 + THREADS_PER_BLOCK) * w + (ii - 4)];
    }
    if (loc_id_x < 8 && loc_id_y < 8 && (jj - 4 + THREADS_PER_BLOCK) < h && (ii - 4 + THREADS_PER_BLOCK) < w) // loading 8 * 8 lower right corner
    {
        bayer[(loc_id_x + THREADS_PER_BLOCK) + (loc_id_y + THREADS_PER_BLOCK) * (s_w)] = bayer_in[(jj - 4 + THREADS_PER_BLOCK) * w + (ii - 4 + THREADS_PER_BLOCK)];
    }
    barrier(CLK_LOCAL_MEM_FENCE);

}

#define THREADS_PER_BLOCK 16
inline void loadDataFromImage(local ushort * bayer, read_only image2d_t bayer_in,
    const int jj, const int ii, const int w, const int h, const int s_w)
{
    //if (threadIdx.x < 5)
    //loading overlapped image
    int loc_id_x = get_local_id(0);
    int loc_id_y = get_local_id(1);

    if (jj >= 4 && ii >= 4 && (jj - 4) < h && (ii - 4) < w) // loading 16 x 16 uper left coorner
    {
        //bayer[loc_id_x + loc_id_y * (s_w)] = bayer_in[(jj - 4) * w + (ii - 4)];
        bayer[loc_id_x + loc_id_y * (s_w)] = 
        read_imagef(bayer_in, (int2)(ii - 4, jj -4)).x * 65535.0f;
    }
    if (loc_id_x < 8 && jj >= 4 && (jj - 4) < h && (ii - 4 + THREADS_PER_BLOCK) < w) // loading 16 * 8 upper right corner
    {
        bayer[(loc_id_x + THREADS_PER_BLOCK) + loc_id_y * (s_w)] = 
        read_imagef(bayer_in, (int2)(ii - 4 + THREADS_PER_BLOCK, jj - 4)).x * 65535.0f;
    }
    if (loc_id_y < 8 && ii >= 4 && (ii - 4) < w && (jj - 4 + THREADS_PER_BLOCK) < h) // loading 8 * 16 lower left corner
    {
        bayer[loc_id_x + (loc_id_y + THREADS_PER_BLOCK) * (s_w)] = 
        read_imagef(bayer_in, (int2)(ii - 4, jj - 4 + THREADS_PER_BLOCK)).x * 65535.0f;
    }
    if (loc_id_x < 8 && loc_id_y < 8 && (jj - 4 + THREADS_PER_BLOCK) < h && (ii - 4 + THREADS_PER_BLOCK) < w) // loading 8 * 8 lower right corner
    {
        bayer[(loc_id_x + THREADS_PER_BLOCK) + (loc_id_y + THREADS_PER_BLOCK) * (s_w)] = 
        read_imagef(bayer_in, (int2)(ii - 4 + THREADS_PER_BLOCK, jj - 4 + THREADS_PER_BLOCK)).x * 65535.0f;
    }
    barrier(CLK_LOCAL_MEM_FENCE);

}


inline void
demosaic_dfpd(local const ushort * bayer, int bayer_pattern,
    local ushort * R, local ushort * B, local ushort * G_v, local ushort * G_h,
    local ushort * D_v, local ushort * D_h, int w, int h, int s_w)
{

    int i = get_local_id(0) + 2;
    int j = get_local_id(1) + 2;

    //if (threadIdx.x < 5)
    //loading overlapped image
    //if (jj >= 4 && ii >= 4) // 16 x 16 uper left coorner
    {
        interpolateGreen(bayer, bayer_pattern, G_h, G_v, D_h, D_v, j, i, s_w);
    }
    if (i < 6) // 16 * 8 upper right corner
    {
        interpolateGreen(bayer, bayer_pattern, G_h, G_v, D_h, D_v, j, i + THREADS_PER_BLOCK, s_w);
    }
    if (j < 6) // 8 * 16 lower left corner
    {
        interpolateGreen(bayer, bayer_pattern, G_h, G_v, D_h, D_v, j + THREADS_PER_BLOCK, i, s_w);
    }
    if (i < 6 && j < 6) // 8 * 8 lower right corner
    {
        interpolateGreen(bayer, bayer_pattern, G_h, G_v, D_h, D_v, j + THREADS_PER_BLOCK, i + THREADS_PER_BLOCK, s_w);
    }
    barrier(CLK_LOCAL_MEM_FENCE);

    {
        calculateMaskAndGreenCh(bayer, bayer_pattern, G_h, G_v, D_h, D_v, j, i, s_w);
    }
    if (i < 6) // 16 * 8 upper right corner
    {
        calculateMaskAndGreenCh(bayer, bayer_pattern, G_h, G_v, D_h, D_v, j, i + THREADS_PER_BLOCK, s_w);
    }
    if (j < 6) // 8 * 16 lower left corner
    {
        calculateMaskAndGreenCh(bayer, bayer_pattern, G_h, G_v, D_h, D_v, j + THREADS_PER_BLOCK, i, s_w);
    }
    if (i < 6 && j < 6) // 8 * 8 lower right corner
    {
        calculateMaskAndGreenCh(bayer, bayer_pattern, G_h, G_v, D_h, D_v, j + THREADS_PER_BLOCK, i + THREADS_PER_BLOCK, s_w);
    }
    barrier(CLK_LOCAL_MEM_FENCE);

    {
        calculateRedBlueOnGreenCh(bayer, bayer_pattern, G_v, R, B, j, i, s_w);
    }
    if (i < 6) // 16 * 8 upper right corner
    {
        calculateRedBlueOnGreenCh(bayer, bayer_pattern, G_v, R, B, j, i + THREADS_PER_BLOCK, s_w);
    }
    if (j < 6) // 8 * 16 lower left corner
    {
        calculateRedBlueOnGreenCh(bayer, bayer_pattern, G_v, R, B, j + THREADS_PER_BLOCK, i, s_w);
    }
    if (i < 6 && j < 6) // 8 * 8 lower right corner
    {
        calculateRedBlueOnGreenCh(bayer, bayer_pattern, G_v, R, B, j + THREADS_PER_BLOCK, i + THREADS_PER_BLOCK, s_w);
    }
    barrier(CLK_LOCAL_MEM_FENCE);

    {
        calculateRedBlueOnRedBlueCh(bayer, bayer_pattern, G_h, R, B, j, i, s_w);
    }
    if (i < 6) // 16 * 8 upper right corner
    {
        calculateRedBlueOnRedBlueCh(bayer, bayer_pattern, G_h, R, B, j, i + THREADS_PER_BLOCK, s_w);
    }
    if (j < 6) // 8 * 16 lower left corner
    {
        calculateRedBlueOnRedBlueCh(bayer, bayer_pattern, G_h, R, B, j + THREADS_PER_BLOCK, i, s_w);
    }
    if (i < 6 && j < 6) // 8 * 8 lower right corner
    {
        calculateRedBlueOnRedBlueCh(bayer, bayer_pattern, G_h, R, B, j + THREADS_PER_BLOCK, i + THREADS_PER_BLOCK, s_w);
    }
    barrier(CLK_LOCAL_MEM_FENCE);
}


//kernel void dfpd_demosaic_alphabuffer_toimage_kernel(const uint8_t * bayer_in, const uint8_t * alpha_in, int bayer_pattern, cudaSurfaceObject_t out, int w, int h)
//{
//    int ii = blockDim.x * blockIdx.x + threadIdx.x;
//    int jj = blockDim.y * blockIdx.y + threadIdx.y;
//
//    __shared__ uint8_t bayer[(THREADS_PER_BLOCK + 8) * (THREADS_PER_BLOCK + 8)];
//    __shared__ uint8_t G_h[(THREADS_PER_BLOCK + 8) * (THREADS_PER_BLOCK + 8)];
//    __shared__ float D_h[(THREADS_PER_BLOCK + 8) * (THREADS_PER_BLOCK + 8)];
//    __shared__ float D_v[(THREADS_PER_BLOCK + 8) * (THREADS_PER_BLOCK + 8)];
//    __shared__ uint8_t G_v[(THREADS_PER_BLOCK + 8) * (THREADS_PER_BLOCK + 8)];
//    __shared__ uint8_t R[(THREADS_PER_BLOCK + 8) * (THREADS_PER_BLOCK + 8)];
//    __shared__ uint8_t B[(THREADS_PER_BLOCK + 8) * (THREADS_PER_BLOCK + 8)];
//
//    const int s_w = THREADS_PER_BLOCK + 8;
//
//    loadDataFromBuffer(bayer, bayer_in, jj, ii, w, h, s_w);
//
//    demosaic_dfpd(bayer, bayer_pattern,
//        R, B, G_v, G_h,
//        D_v, D_h, w, h, s_w);
//
//    int i = threadIdx.x + 4;
//    int j = threadIdx.y + 4;
//
//    if (jj < h && ii < w)
//    {
//        surf2Dwrite(make_uchar4(
//            R[i + j * s_w],
//            G_v[i + j * s_w],
//            B[i + j * s_w],
//            alpha_in[jj * w + ii]), out, ii * sizeof(uchar4), jj);
//    }
//}

inline float GammaCompress_sRGB(float x)
{
    if (x <= 0.0031308)
        return x * 12.92f;   
    else
        return 1.055f * pow(x, 1.0f / 2.4f) - 0.055f;
}

inline float exposureRamp(float x,const float white, const float black, const float min_black)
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
        return min((x - black) * slope, 1.0f);

    float y = x - (black - radius);

    return q_scale * y * y;
}


float exposureTone(float x, float exposure)
{
    if (exposure >= 0.0f)
    {
        const float slope = pow(2.0f, exposure);
        const float a = 16.0f / 9.0f * (1.0f - slope);
        const float b = slope - 0.5f * a;
        const float c = 1.0f - a - b;
        if (x <= 0.25f)
            return x * slope;
        else
            return (a * x + b) * x + c;
    }
    else
    {
        return x;
    }
}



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
    int hue_division,
    int sat_division,
    int val_division,
    const float4  rgb)
{
    float4 hsv = rgb2hsv(rgb);
    float hScale = (hue_division < 2) ? 0.0f : (hue_division * (1.0f / 6.0f));
    float sScale = (float)(sat_division - 1);
    float vScale = (float)(val_division - 1);
    
    float hScaled = hsv.x * hScale;
    float sScaled = hsv.y * sScale;
    float vScaled = hsv.z * vScale;
    
    const sampler_t samplerA = CLK_NORMALIZED_COORDS_FALSE |
        CLK_ADDRESS_CLAMP_TO_EDGE |
        CLK_FILTER_LINEAR;
    
    float4 shift_scale = read_imagef(hue_sat_map, samplerA, 
        (float4)(sScaled + 0.5f, hScaled + 0.5f, vScaled + 0.5f, 1.0f));
    
    shift_scale.x *= (6.0f / 360.0f);	// Convert to internal hue range.
    
    hsv.x += shift_scale.x;
    
    hsv.y = min(hsv.y * shift_scale.y, 1.0f);
    
    hsv.z = clamp(hsv.z * shift_scale.z, 0.0f, 1.0f);

   

   return hsv2rgb(hsv);
}


kernel void dfpd_demosaic_image_image_avalue_kernel(
    read_only image2d_t bayer_in,
    write_only image2d_t rgb_out,
     int bayer_pattern, int w, int h,
    global const float * T_RGB_cam,

    //hue sat map params
    read_only image3d_t hue_sat_map,
    const int hue_division,
    const int sat_division,
    const int val_division,

    //exposure curve params
    float white,
    float black,
    float min_black,

    //look table params
    read_only image3d_t look_table,
    const int look_hue_division,
    const int look_sat_division,
    const int look_val_division,

    //tone mapping
    float exposure_tone,
    read_only image1d_t tone_mapping_table,
    int table_size,

    //final image
    global const float * T_Final_RGB)
{
    
    int ii = get_global_id(0);//blockDim.x * blockIdx.x + threadIdx.x;
    int jj = get_global_id(1);

    //if (ii == 0 && jj == 0)
    //    printf(" %d %d %d\n", bayer_pattern, w, h);
    
    local ushort bayer[(THREADS_PER_BLOCK + 8) * (THREADS_PER_BLOCK + 8)];
    local ushort G_h[(THREADS_PER_BLOCK + 8) * (THREADS_PER_BLOCK + 8)];
    local ushort D_h[(THREADS_PER_BLOCK + 8) * (THREADS_PER_BLOCK + 8)];
    local ushort D_v[(THREADS_PER_BLOCK + 8) * (THREADS_PER_BLOCK + 8)];
    local ushort G_v[(THREADS_PER_BLOCK + 8) * (THREADS_PER_BLOCK + 8)];
    local ushort R[(THREADS_PER_BLOCK + 8) * (THREADS_PER_BLOCK + 8)];
    local ushort B[(THREADS_PER_BLOCK + 8) * (THREADS_PER_BLOCK + 8)];

    const int s_w = THREADS_PER_BLOCK + 8;

    //loadDataFromBuffer(bayer, bayer_in, jj, ii, w, h, s_w);
    loadDataFromImage(bayer, bayer_in, jj, ii, w, h, s_w);

    demosaic_dfpd(bayer, bayer_pattern,
        R, B, G_v, G_h,
        D_v, D_h, w, h, s_w);

    int i = get_local_id(0) + 4;
    int j = get_local_id(1) + 4;

    if (jj < h && ii < w)
    {
        float4 rgb = (float4)(
            clamp((T_RGB_cam[0] * R[i + j * s_w] + T_RGB_cam[1] * G_v[i + j * s_w] + T_RGB_cam[2] * B[i + j * s_w]) / 65535.0f, 0.0f, 1.0f),
            clamp((T_RGB_cam[3] * R[i + j * s_w] + T_RGB_cam[4] * G_v[i + j * s_w] + T_RGB_cam[5] * B[i + j * s_w]) / 65535.0f, 0.0f, 1.0f),
            clamp((T_RGB_cam[6] * R[i + j * s_w] + T_RGB_cam[7] * G_v[i + j * s_w] + T_RGB_cam[8] * B[i + j * s_w]) / 65535.0f, 0.0f, 1.0f),
            1.0f);


        //hue sat correction
        rgb = hue_sat_correction(hue_sat_map, hue_division, sat_division, val_division, rgb);

        //exposure curv
        rgb.x = exposureRamp(rgb.x, white, black, min_black);
        rgb.y = exposureRamp(rgb.y, white, black, min_black);
        rgb.z = exposureRamp(rgb.z, white, black, min_black);

        //look table
        rgb = hue_sat_correction(look_table, look_hue_division, look_sat_division, look_val_division, rgb);

        //tone mapping
        const sampler_t samplerA = CLK_NORMALIZED_COORDS_FALSE |
            CLK_ADDRESS_CLAMP_TO_EDGE |
            CLK_FILTER_LINEAR;
        rgb.x = exposureTone(rgb.x, exposure_tone);
        rgb.x = read_imagef(tone_mapping_table, samplerA, rgb.x * (table_size - 1.0f) + 0.5f).x;
        rgb.y = exposureTone(rgb.y, exposure_tone);
        rgb.y = read_imagef(tone_mapping_table, samplerA, rgb.y * (table_size - 1.0f) + 0.5f).x;
        rgb.z = exposureTone(rgb.z, exposure_tone);
        rgb.z = read_imagef(tone_mapping_table, samplerA, rgb.z * (table_size - 1.0f) + 0.5f).x;


        //final conversion
        rgb = (float4)(
            clamp(T_Final_RGB[0] * rgb.x + T_Final_RGB[1] * rgb.y + T_Final_RGB[2] * rgb.z, 0.0f, 1.0f),
            clamp(T_Final_RGB[3] * rgb.x + T_Final_RGB[4] * rgb.y + T_Final_RGB[5] * rgb.z, 0.0f, 1.0f),
            clamp(T_Final_RGB[6] * rgb.x + T_Final_RGB[7] * rgb.y + T_Final_RGB[8] * rgb.z, 0.0f, 1.0f),
            1.0f);

        //apply srgb gamma
        write_imagef(rgb_out,
            (int2)(ii, jj) ,
            (float4)(
                GammaCompress_sRGB(rgb.x),
                GammaCompress_sRGB(rgb.y),
                GammaCompress_sRGB(rgb.z),
                1.0f));
                
        //write_imagef(rgb_out,
        //    (int2)(ii, jj) ,
        //    (float4)(1.0f,1.0f,1.0f,1.0f));
    }
}
//__global__ void dfpd_demosaic_alphabuffer_tobuffer_kernel(const uint8_t * bayer_in, const uint8_t * alpha_in, int bayer_pattern, uint8_t * out, int w, int h)
//{
//    int ii = blockDim.x * blockIdx.x + threadIdx.x;
//    int jj = blockDim.y * blockIdx.y + threadIdx.y;
//
//    __shared__ uint8_t bayer[(THREADS_PER_BLOCK + 8) * (THREADS_PER_BLOCK + 8)];
//    __shared__ uint8_t G_h[(THREADS_PER_BLOCK + 8) * (THREADS_PER_BLOCK + 8)];
//    __shared__ float D_h[(THREADS_PER_BLOCK + 8) * (THREADS_PER_BLOCK + 8)];
//    __shared__ float D_v[(THREADS_PER_BLOCK + 8) * (THREADS_PER_BLOCK + 8)];
//    __shared__ uint8_t G_v[(THREADS_PER_BLOCK + 8) * (THREADS_PER_BLOCK + 8)];
//    __shared__ uint8_t R[(THREADS_PER_BLOCK + 8) * (THREADS_PER_BLOCK + 8)];
//    __shared__ uint8_t B[(THREADS_PER_BLOCK + 8) * (THREADS_PER_BLOCK + 8)];
//
//    const int s_w = THREADS_PER_BLOCK + 8;
//
//    loadDataFromBuffer(bayer, bayer_in, jj, ii, w, h, s_w);
//
//    demosaic_dfpd(bayer, bayer_pattern,
//        R, B, G_v, G_h,
//        D_v, D_h, w, h, s_w);
//
//    int i = threadIdx.x + 4;
//    int j = threadIdx.y + 4;
//
//    if (jj < h && ii < w)
//    {
//        out[(jj * w + ii) * 4 + 0] = R[i + j * s_w];
//        out[(jj * w + ii) * 4 + 1] = G_v[i + j * s_w];
//        out[(jj * w + ii) * 4 + 2] = B[i + j * s_w];
//        out[(jj * w + ii) * 4 + 3] = alpha_in[jj * w + ii];
//    }
//}
//__global__ void dfpd_demosaic_alphavalue_tobuffer_kernel(const uint8_t * bayer_in, const uint8_t alpha_in, int bayer_pattern, uint8_t * out, int w, int h)
//{
//    int ii = blockDim.x * blockIdx.x + threadIdx.x;
//    int jj = blockDim.y * blockIdx.y + threadIdx.y;
//
//    __shared__ uint8_t bayer[(THREADS_PER_BLOCK + 8) * (THREADS_PER_BLOCK + 8)];
//    __shared__ uint8_t G_h[(THREADS_PER_BLOCK + 8) * (THREADS_PER_BLOCK + 8)];
//    __shared__ float D_h[(THREADS_PER_BLOCK + 8) * (THREADS_PER_BLOCK + 8)];
//    __shared__ float D_v[(THREADS_PER_BLOCK + 8) * (THREADS_PER_BLOCK + 8)];
//    __shared__ uint8_t G_v[(THREADS_PER_BLOCK + 8) * (THREADS_PER_BLOCK + 8)];
//    __shared__ uint8_t R[(THREADS_PER_BLOCK + 8) * (THREADS_PER_BLOCK + 8)];
//    __shared__ uint8_t B[(THREADS_PER_BLOCK + 8) * (THREADS_PER_BLOCK + 8)];
//
//    const int s_w = THREADS_PER_BLOCK + 8;
//
//    loadDataFromBuffer(bayer, bayer_in, jj, ii, w, h, s_w);
//
//    demosaic_dfpd(bayer, bayer_pattern,
//        R, B, G_v, G_h,
//        D_v, D_h, w, h, s_w);
//
//    int i = threadIdx.x + 4;
//    int j = threadIdx.y + 4;
//
//    if (jj < h && ii < w)
//    {
//        out[(jj * w + ii) * 4 + 0] = R[i + j * s_w];
//        out[(jj * w + ii) * 4 + 1] = G_v[i + j * s_w];
//        out[(jj * w + ii) * 4 + 2] = B[i + j * s_w];
//        out[(jj * w + ii) * 4 + 3] = alpha_in;
//    }
//
//}

