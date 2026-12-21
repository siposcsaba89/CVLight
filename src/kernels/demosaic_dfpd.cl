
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
    local ushort * G_h,local  ushort * G_v,local  float * D_h,local  float * D_v, int j, int i,
    int s_w)
{
    const float green_filter[]= { -0.25f, 0.5f, 0.5f, 0.5f, -0.25f };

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
        D_h[j*s_w + i - 0] = 0.0f;
        D_v[j*s_w + i - 0] = 0.0f;
    }
}

inline void calculateMaskAndGreenCh(local const ushort * bayer, int pattern,
    local ushort * G_h, local ushort * G_v, local const float * D_h, local const float * D_v, int j, int i,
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
// Work-group / output tile size. The host must launch this kernel with a
// THREADS_PER_BLOCK x THREADS_PER_BLOCK local size (see cv_light.cpp / rgb_linearize.cpp).
#define THREADS_PER_BLOCK 16

// Halo of the local tile around the 16x16 output tile, derived by tracing the
// read footprint of every stage back from the output (tile coords, output = [0,15]):
//   stage 4 calculateRedBlueOnRedBlueCh at [0,15]  reads R/B at +-1, mask at 0
//   stage 3 calculateRedBlueOnGreenCh   at [-1,16] reads G at +-1, bayer at +-1
//   stage 2 calculateMaskAndGreenCh     at [-2,17] reads D_h/D_v at -2..+2
//   stage 1 interpolateGreen            at [-4,19] reads bayer at -2..+4
//   => bayer is needed at [-6,23]: 6 pixels before, 8 pixels after the output tile.
// DFPD_HALO_LO must be even so that the local-tile Bayer parity equals the global one.
#define DFPD_HALO_LO 6
#define DFPD_HALO_HI 8
#define DFPD_S_W (THREADS_PER_BLOCK + DFPD_HALO_LO + DFPD_HALO_HI)
#define DFPD_TILE_SIZE (DFPD_S_W * DFPD_S_W)

// Mirror (reflect-101) a coordinate into [0, n). Reflecting without duplicating
// the edge pixel preserves the Bayer parity of the coordinate.
inline int dfpdMirror(int x, int n)
{
    if (x < 0)
        x = -x;
    if (x >= n)
        x = 2 * (n - 1) - x;
    return clamp(x, 0, n - 1);
}

inline void loadDataFromBuffer(local ushort * bayer, global const uint16_t * bayer_in,
    const int w, const int h)
{
    const int org_x = (int)get_group_id(0) * THREADS_PER_BLOCK - DFPD_HALO_LO;
    const int org_y = (int)get_group_id(1) * THREADS_PER_BLOCK - DFPD_HALO_LO;
    const int lid = get_local_id(1) * get_local_size(0) + get_local_id(0);
    const int lsize = get_local_size(0) * get_local_size(1);

    for (int idx = lid; idx < DFPD_TILE_SIZE; idx += lsize)
    {
        const int gx = dfpdMirror(org_x + idx % DFPD_S_W, w);
        const int gy = dfpdMirror(org_y + idx / DFPD_S_W, h);
        bayer[idx] = bayer_in[gy * w + gx];
    }
    barrier(CLK_LOCAL_MEM_FENCE);
}

inline void loadDataFromImage(local ushort * bayer, read_only image2d_t bayer_in,
    const int w, const int h)
{
    const sampler_t samplerA = CLK_NORMALIZED_COORDS_FALSE |
        CLK_ADDRESS_CLAMP_TO_EDGE |
        CLK_FILTER_NEAREST;

    const int org_x = (int)get_group_id(0) * THREADS_PER_BLOCK - DFPD_HALO_LO;
    const int org_y = (int)get_group_id(1) * THREADS_PER_BLOCK - DFPD_HALO_LO;
    const int lid = get_local_id(1) * get_local_size(0) + get_local_id(0);
    const int lsize = get_local_size(0) * get_local_size(1);

    for (int idx = lid; idx < DFPD_TILE_SIZE; idx += lsize)
    {
        const int gx = dfpdMirror(org_x + idx % DFPD_S_W, w);
        const int gy = dfpdMirror(org_y + idx / DFPD_S_W, h);
        bayer[idx] = convert_ushort_sat_rte(
            read_imagef(bayer_in, samplerA, (int2)(gx, gy)).x * 65535.0f);
    }
    barrier(CLK_LOCAL_MEM_FENCE);
}


inline void
demosaic_dfpd(local const ushort * bayer, int bayer_pattern,
    local ushort * R, local ushort * B, local ushort * G_v, local ushort * G_h,
    local float * D_v, local float * D_h, int s_w)
{
    // Every stage runs over a square region of the tile (tile coords relative to the
    // output tile origin, see DFPD_HALO_LO comment) and is distributed over all
    // work-items of the group with a strided loop.
    const int lid = get_local_id(1) * get_local_size(0) + get_local_id(0);
    const int lsize = get_local_size(0) * get_local_size(1);

    // stage 1: G_h, G_v, D_h, D_v at [-4, 19]
    {
        const int n = THREADS_PER_BLOCK + 8;
        const int o = DFPD_HALO_LO - 4;
        for (int idx = lid; idx < n * n; idx += lsize)
            interpolateGreen(bayer, bayer_pattern, G_h, G_v, D_h, D_v,
                o + idx / n, o + idx % n, s_w);
    }
    barrier(CLK_LOCAL_MEM_FENCE);

    // stage 2: direction mask (into G_h) and green (into G_v) at [-2, 17]
    {
        const int n = THREADS_PER_BLOCK + 4;
        const int o = DFPD_HALO_LO - 2;
        for (int idx = lid; idx < n * n; idx += lsize)
            calculateMaskAndGreenCh(bayer, bayer_pattern, G_h, G_v, D_h, D_v,
                o + idx / n, o + idx % n, s_w);
    }
    barrier(CLK_LOCAL_MEM_FENCE);

    // stage 3: R/B on green sites at [-1, 16]
    {
        const int n = THREADS_PER_BLOCK + 2;
        const int o = DFPD_HALO_LO - 1;
        for (int idx = lid; idx < n * n; idx += lsize)
            calculateRedBlueOnGreenCh(bayer, bayer_pattern, G_v, R, B,
                o + idx / n, o + idx % n, s_w);
    }
    barrier(CLK_LOCAL_MEM_FENCE);

    // stage 4: R/B on red/blue sites at [0, 15]
    {
        const int n = THREADS_PER_BLOCK;
        const int o = DFPD_HALO_LO;
        for (int idx = lid; idx < n * n; idx += lsize)
            calculateRedBlueOnRedBlueCh(bayer, bayer_pattern, G_h, R, B,
                o + idx / n, o + idx % n, s_w);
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

// unused copy of tone_mapping.cl's exposureTone; see there (only negative exposure applies)
float exposureTone(float x, float exposure)
{
    if (exposure < 0.0f)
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


//inline float4 hue_sat_correction(
//    read_only image3d_t hue_sat_map,
//    int hue_division,
//    int sat_division,
//    int val_division,
//    const float4  rgb)
//{
//    float4 hsv = rgb2hsv(rgb);
//    float hScale = (hue_division < 2) ? 0.0f : (hue_division * (1.0f / 6.0f));
//    float sScale = (float)(sat_division - 1);
//    float vScale = (float)(val_division - 1);
//    
//    float hScaled = hsv.x * hScale;
//    float sScaled = hsv.y * sScale;
//    float vScaled = hsv.z * vScale;
//    
//    const sampler_t samplerA = CLK_NORMALIZED_COORDS_FALSE |
//        CLK_ADDRESS_CLAMP_TO_EDGE |
//        CLK_FILTER_LINEAR;
//    
//    float4 shift_scale = read_imagef(hue_sat_map, samplerA, 
//        (float4)(sScaled + 0.5f, hScaled + 0.5f, vScaled + 0.5f, 1.0f));
//    
//    shift_scale.x *= (6.0f / 360.0f);	// Convert to internal hue range.
//    
//    hsv.x += shift_scale.x;
//    
//    hsv.y = min(hsv.y * shift_scale.y, 1.0f);
//    
//    hsv.z = clamp(hsv.z * shift_scale.z, 0.0f, 1.0f);
//
//   
//
//   return hsv2rgb(hsv);
//}


kernel __attribute__((reqd_work_group_size(THREADS_PER_BLOCK, THREADS_PER_BLOCK, 1)))
void dfpd_demosaic_image_image_avalue_kernel(
    read_only image2d_t bayer_in,
    write_only image2d_t rgb_out,
    int bayer_pattern,
    int w,
    int h)
{
    // global size is rounded up to a multiple of THREADS_PER_BLOCK; every work-item
    // must still take part in the tile load / barriers, only the final write is guarded.
    const int ii = get_global_id(0);
    const int jj = get_global_id(1);

    local ushort bayer[DFPD_TILE_SIZE];
    local ushort G_h[DFPD_TILE_SIZE];
    local ushort G_v[DFPD_TILE_SIZE];
    local ushort R[DFPD_TILE_SIZE];
    local ushort B[DFPD_TILE_SIZE];
    local float D_h[DFPD_TILE_SIZE];
    local float D_v[DFPD_TILE_SIZE];

    const int s_w = DFPD_S_W;

    // Every local entry read by the stages is written by a previous stage (see the
    // halo derivation above), so no zero initialisation is necessary.
    loadDataFromImage(bayer, bayer_in, w, h);

    demosaic_dfpd(bayer, bayer_pattern,
        R, B, G_v, G_h,
        D_v, D_h, s_w);

    const int i = get_local_id(0) + DFPD_HALO_LO;
    const int j = get_local_id(1) + DFPD_HALO_LO;

    if (jj < h && ii < w)
    {
        write_imagef(rgb_out,
            (int2)(ii, jj) ,
            (float4)(
                R[i + j * s_w] / 65535.0f,
                G_v[i + j * s_w] / 65535.0f,
                B[i + j * s_w] / 65535.0f,
                1.0f));
    }
}

kernel void sub_sampling_demosaic_image(
    read_only image2d_t bayer_in,
    write_only image2d_t rgb_out,
    write_only image2d_t bayer_from_rgb_out,
    int bayer_pattern,
    int w,
    int h)
{
    int ii = get_global_id(0);
    int jj = get_global_id(1);

    const sampler_t samplerA = CLK_NORMALIZED_COORDS_FALSE |
        CLK_ADDRESS_CLAMP_TO_EDGE |
        CLK_FILTER_NEAREST;

    float va00 = read_imagef(bayer_in, samplerA, (float2)(ii * 2 + 0.5f, jj * 2 + 0.5f)).x;
    float va01 = read_imagef(bayer_in, samplerA, (float2)(ii * 2 + 1.5f, jj * 2 + 0.5f)).x;
    float va10 = read_imagef(bayer_in, samplerA, (float2)(ii * 2 + 0.5f, jj * 2 + 1.5f)).x;
    float va11 = read_imagef(bayer_in, samplerA, (float2)(ii * 2 + 1.5f, jj * 2 + 1.5f)).x;

    float4 res;
    res.w = 1.0f;
    if (isRed(jj * 2, ii * 2, bayer_pattern)) // RGGB
    {
        res.x = va00;
        res.y = (va01 + va10) / 2.0f;
        res.z = va11;
    }
    else if (isBlue(jj * 2, ii * 2, bayer_pattern)) // BGGR
    {
        res.z = va00;
        res.y = (va01 + va10) / 2.0f;
        res.x = va11;
    }
    else if (isRed(jj * 2, ii * 2 + 1, bayer_pattern)) // GRBG
    {
        res.x = va01;
        res.y = (va00 + va11) / 2.0f;
        res.z = va10;
    }
    else // GBRG
    {
        res.z = va01;
        res.y = (va00 + va11) / 2.0f;
        res.x = va10;
    }
    write_imagef(rgb_out, (int2)(ii, jj), res);

    float bayer_val = res.y;
    if (isRed(jj, ii, bayer_pattern)) // RGGB
    {
        bayer_val = res.x;
    }
    else if (isBlue(jj, ii , bayer_pattern)) // BGGR
    {
        bayer_val = res.z;
    }

    write_imagef(bayer_from_rgb_out, (int2)(ii, jj), bayer_val);
}


