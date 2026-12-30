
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

// Local values: LOCAL_BLACK is black and LOCAL_BLACK + LOCAL_RANGE a clipped value of the channel with the multiplier 1.
#define LOCAL_BLACK 8192.0f
#define LOCAL_RANGE 57343.0f
#define DIRECTION_EPSILON 0.005f

inline __attribute__((always_inline)) float estimateGreen(local const ushort * bayer, int index, int step)
{
    const float green = -0.25f * bayer[index - 2 * step] + 0.5f * bayer[index - step] + 0.5f * bayer[index] +
        0.5f * bayer[index + step] - 0.25f * bayer[index + 2 * step];
    return clamp(green, 0.0f, 65535.0f);
}

inline void interpolateGreen(local const ushort * bayer, int pattern,
    local ushort * G_h, local ushort * G_v, local float * D_h, local float * D_v, int j, int i,
    int s_w)
{
    const int index = j * s_w + i;
    const float value = bayer[index];
    if (isRed(j, i, pattern) || isBlue(j, i, pattern))
    {
        const float horizontal = estimateGreen(bayer, index, 1);
        const float vertical = estimateGreen(bayer, index, s_w);
        D_h[index] = fabs((value - horizontal) - (bayer[index + 2] - estimateGreen(bayer, index + 2, 1)));
        D_v[index] = fabs((value - vertical) - (bayer[index + 2 * s_w] - estimateGreen(bayer, index + 2 * s_w, s_w)));
        G_h[index] = convert_ushort_sat_rte(horizontal);
        G_v[index] = convert_ushort_sat_rte(vertical);
    }
    else
    {
        G_h[index] = bayer[index];
        G_v[index] = bayer[index];
        D_h[index] = 0.0f;
        D_v[index] = 0.0f;
    }
}

// Afterwards G_v holds the green value and G_h the weight of the horizontal direction.
inline void calculateWeightAndGreenCh(int pattern,
    local ushort * G_h, local ushort * G_v, local const float * D_h, local const float * D_v, int j, int i,
    int s_w)
{
    if (isRed(j, i, pattern) || isBlue(j, i, pattern))
    {
        const float d_h = D_h[i - 2 + (j - 2) * s_w] + D_h[i + (j - 2) * s_w] +
            D_h[i - 1 + (j - 1) * s_w] +
            3.0f * D_h[i - 2 + j * s_w] + 3.0f * D_h[i + j * s_w] +
            D_h[i - 1 + (j + 1) * s_w] +
            D_h[i - 2 + (j + 2) * s_w] + D_h[i + (j + 2) * s_w];

        const float d_v = D_v[i - 2 + (j - 2) * s_w] + 3.0f * D_v[i + (j - 2) * s_w] + D_v[i + 2 + (j - 2) * s_w] +
            D_v[i - 1 + (j - 1) * s_w] + D_v[i + 1 + (j - 1) * s_w] +
            D_v[i - 2 + j * s_w] + 3.0f * D_v[i + j * s_w] + D_v[i + 2 + j * s_w];
        const float weight = d_v * d_v / (d_v * d_v + d_h * d_h + DIRECTION_EPSILON);
        const int index = i + j * s_w;
        G_v[index] = convert_ushort_sat_rte(mix((float)G_v[index], (float)G_h[index], weight));
        G_h[index] = convert_ushort_sat_rte(weight * 65535.0f);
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
        R[j * s_w + i] = convert_ushort_sat_rte(r);
        B[j * s_w + i] = convert_ushort_sat_rte(b);
    }
    else if (isGreenBlue(j, i, pattern))
    {
        B[j * s_w + i] = convert_ushort_sat_rte(r);
        R[j * s_w + i] = convert_ushort_sat_rte(b);
    }
}

inline void calculateRedBlueOnRedBlueCh(local const ushort * bayer, int pattern,
    local const ushort * weight,
    local ushort * R, local ushort * B, int j, int i,
    int s_w)
{
    const bool blue = isBlue(j, i, pattern);
    if (blue || isRed(j, i, pattern))
    {
        const int index = j * s_w + i;
        const float horizontal = ((float)R[index - 1] + R[index + 1] - B[index - 1] - B[index + 1]) * 0.5f;
        const float vertical = ((float)R[index - s_w] + R[index + s_w] - B[index - s_w] - B[index + s_w]) * 0.5f;
        const float difference = mix(vertical, horizontal, weight[index] / 65535.0f);
        const ushort own = bayer[index];
        const ushort other = convert_ushort_sat_rte(own + (blue ? difference : -difference));
        R[index] = blue ? other : own;
        B[index] = blue ? own : other;
    }
}
// Work-group / output tile size. The host must launch this kernel with a
// THREADS_PER_BLOCK x THREADS_PER_BLOCK local size (see cv_light.cpp / rgb_linearize.cpp).
#define THREADS_PER_BLOCK 16

// Halo of the local tile around the 16x16 output tile, derived by tracing the
// read footprint of every stage back from the output (tile coords, output = [0,15]):
//   stage 4 calculateRedBlueOnRedBlueCh at [0,15]  reads R/B at +-1, weight at 0
//   stage 3 calculateRedBlueOnGreenCh   at [-1,16] reads G at +-1, bayer at +-1
//   stage 2 calculateWeightAndGreenCh   at [-2,17] reads D_h/D_v at -2..+2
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

// A root that is straight below black and nearly straight everywhere when curve is large. It keeps 0 and 1. Without a curve nothing changes.
inline float toCurve(float value, float curve)
{
    return curve > 0.0f ? value * (sqrt(1.0f + curve) + sqrt(curve)) / (sqrt(max(value, 0.0f) + curve) + sqrt(curve)) : value;
}

inline float3 fromCurve(float3 value, float curve)
{
    if (curve <= 0.0f)
        return value;
    const float3 root = value / (sqrt(1.0f + curve) + sqrt(curve));
    return root * (max(root, 0.0f) + 2.0f * sqrt(curve));
}

inline void loadDataFromImage(local ushort * bayer, read_only image2d_t bayer_in,
    const int w, const int h, const int pattern, const float black, const float white, const float brightest, const float3 multipliers, const float curve)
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
        const float value = (min(read_imagef(bayer_in, samplerA, (int2)(gx, gy)).x, brightest) - black) / (white - black);
        const float multiplier = isRed(gy, gx, pattern) ? multipliers.x : isBlue(gy, gx, pattern) ? multipliers.z : multipliers.y;
        bayer[idx] = convert_ushort_sat_rte(toCurve(value * multiplier, curve) * LOCAL_RANGE + LOCAL_BLACK);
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

    // stage 2: direction weight (into G_h) and green (into G_v) at [-2, 17]
    {
        const int n = THREADS_PER_BLOCK + 4;
        const int o = DFPD_HALO_LO - 2;
        for (int idx = lid; idx < n * n; idx += lsize)
            calculateWeightAndGreenCh(bayer_pattern, G_h, G_v, D_h, D_v,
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
    float curve,
    int w,
    int h,
    float black,
    float white,
    float brightest,
    float red,
    float green,
    float blue,
    float lowest,
    float highest,
    float output_black)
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
    const float3 multipliers = (float3)(red, green, blue);
    loadDataFromImage(bayer, bayer_in, w, h, bayer_pattern, black, white, brightest, multipliers, curve);

    demosaic_dfpd(bayer, bayer_pattern,
        R, B, G_v, G_h,
        D_v, D_h, s_w);

    const int i = get_local_id(0) + DFPD_HALO_LO;
    const int j = get_local_id(1) + DFPD_HALO_LO;

    if (jj < h && ii < w)
    {
        const int index = i + j * s_w;
        const float3 colour = fromCurve(((float3)(R[index], G_v[index], B[index]) - LOCAL_BLACK) / LOCAL_RANGE, curve) / multipliers;
        write_imagef(rgb_out, (int2)(ii, jj), (float4)(clamp(output_black + (1.0f - output_black) * colour, lowest, highest), 1.0f));
    }
}
