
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
inline void interpolateGreen(local const uint16_t * bayer, int pattern,
    local uint16_t * G_h,local  uint16_t * G_v,local  float * D_h,local  float * D_v, int j, int i,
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
        uint16_t G_hh = (uint16_t)(min(max(green_val, 0.0f), 65535.0f));
        green_val =
            green_filter[0] * bayer[j*s_w + i - 2 + 2] +
            green_filter[1] * bayer[j*s_w + i - 1 + 2] +
            green_filter[2] * bayer[j*s_w + i - 0 + 2] +
            green_filter[3] * bayer[j*s_w + i + 1 + 2] +
            green_filter[4] * bayer[j*s_w + i + 2 + 2];
        uint16_t G_h_2 = (uint16_t)(min(max(green_val, 0.0f), 65535.0f));
        green_val =
            green_filter[0] * bayer[(j - 2)*s_w + i] +
            green_filter[1] * bayer[(j - 1)*s_w + i] +
            green_filter[2] * bayer[(j - 0)*s_w + i] +
            green_filter[3] * bayer[(j + 1)*s_w + i] +
            green_filter[4] * bayer[(j + 2)*s_w + i];
        uint16_t G_vv = (uint16_t)(min(max(green_val, 0.0f), 65535.0f));
        green_val =
            green_filter[0] * bayer[(j - 2 + 2)*s_w + i] +
            green_filter[1] * bayer[(j - 1 + 2)*s_w + i] +
            green_filter[2] * bayer[(j - 0 + 2)*s_w + i] +
            green_filter[3] * bayer[(j + 1 + 2)*s_w + i] +
            green_filter[4] * bayer[(j + 2 + 2)*s_w + i];
        uint16_t G_v_2 = (uint16_t)(min(max(green_val, 0.0f), 65535.0f));

        D_h[j*s_w + i - 0] = fabs((float)(((float)(bayer[j*s_w + i - 0]) - (float)(G_hh)) - ((float)(bayer[j*s_w + i + 2]) - (float)(G_h_2))));
        D_v[j*s_w + i - 0] = fabs((float)(((float)(bayer[j*s_w + i - 0]) - (float)(G_vv)) - ((float)(bayer[(j + 2)*s_w + i]) - (float)(G_v_2))));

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
        uint16_t g = bayer[j*s_w + i - 0];
        G_h[j*s_w + i - 0] = g;
        G_v[j*s_w + i - 0] = g;
        D_h[j*s_w + i - 0] = 0;
        D_v[j*s_w + i - 0] = 0;
    }
}

inline void calculateMaskAndGreenCh(local const uint16_t * bayer, int pattern,
    local uint16_t * G_h, local uint16_t * G_v, local float * D_h, local float * D_v, int j, int i,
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
            D_v[i - 2 + (j - 0) * s_w] + 3 * D_v[i - 0 + (j - 0) * s_w] + D_v[i + 2 + (j - 0) * s_w];
        uint16_t mask = (d_v >= d_h);
        if (mask)
        {
            G_v[i - 0 + (j - 0) * s_w] = G_h[i - 0 + (j - 0) * s_w];
        }
        G_h[i - 0 + (j - 0) * s_w] = mask;
    }
}

inline void calculateRedBlueOnGreenCh(local const uint16_t * bayer, int pattern,
    local uint16_t * G, local uint16_t * R, local uint16_t * B, int j, int i,
    int s_w)
{

    float g = 0, r = 0, b = 0;
    g = G[j * s_w + i];
    r = g + ((float)bayer[j*s_w + i - 1] + (float)bayer[j*s_w + i + 1])*0.5f -
        ((float)G[j*s_w + i - 1] + (float)G[j*s_w + i + 1])*0.5f;
    b = g + ((float)bayer[(j - 1)*s_w + i] + (float)bayer[(j + 1)*s_w + i])*0.5f -
        ((float)G[(j - 1)*s_w + i] + (float)G[(j + 1)*s_w + i])*0.5f;

    if (isGreenRed(j, i, pattern))
    {
        R[j * s_w + i] = fmin(fmax(r, 0.0f), 65535.0f);
        B[j * s_w + i] = fmin(fmax(b, 0.0f), 65535.0f);
    }
    else if (isGreenBlue(j, i, pattern))
    {
        B[j * s_w + i] = fmin(fmax(r, 0.0f), 65535.0f);
        R[j * s_w + i] = fmin(fmax(b, 0.0f), 65535.0f);
    }
}

inline void calculateRedBlueOnRedBlueCh(local const uint16_t * bayer, int pattern,
    local uint16_t * mask,
    local uint16_t * R,local  uint16_t * B, int j, int i,
    int s_w)
{
    //g = G.at<uint8_t>(j, i);
    if (isBlue(j, i, pattern))
    {
        float r = 0, b = bayer[j * s_w + i];
        if (mask[j * s_w + i])
        {
            r = b + (R[j*s_w + i - 1] + (float)R[j*s_w + i + 1]) / 2.f -
                (B[j*s_w + i - 1] + B[j*s_w + i + 1]) / 2.f;
        }
        else
        {
            r = b + (R[(j - 1)*s_w + i] + (float)R[(j + 1)*s_w + i]) / 2.f -
                (B[(j - 1)*s_w + i] + B[(j + 1)*s_w + i]) / 2.f;
        }
        R[j * s_w + i] = min(max(r, 0.0f), 65535.0f);
        B[j * s_w + i] = b;

    }
    else if (isRed(j, i, pattern))
    {
        float r = bayer[j * s_w + i], b = 0;
        if (mask[j * s_w + i])
        {
            b = r + (B[j*s_w + i - 1] + (float)B[j*s_w + i + 1]) / 2.f -
                (R[j*s_w + i - 1] + R[j*s_w + i + 1]) / 2.f;
        }
        else
        {
            b = r + (B[(j - 1)*s_w + i] + (float)B[(j + 1)*s_w + i]) / 2.f -
                (R[(j - 1)*s_w + i] + R[(j + 1)*s_w + i]) / 2.f;
        }
        R[j * s_w + i] = r;
        B[j * s_w + i] = min(max(b, 0.0f), 65535.0f);
    }
}
#define THREADS_PER_BLOCK 16
inline void loadDataFromBuffer(local uint16_t * bayer, global const uint16_t * bayer_in,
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
inline void loadDataFromImage(local uint16_t * bayer, read_only image2d_t bayer_in,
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
        read_imagef(bayer_in, (int2)(ii - 4, jj - 4 + THREADS_PER_BLOCK)).x* 65535.0f;
    }
    if (loc_id_x < 8 && loc_id_y < 8 && (jj - 4 + THREADS_PER_BLOCK) < h && (ii - 4 + THREADS_PER_BLOCK) < w) // loading 8 * 8 lower right corner
    {
        bayer[(loc_id_x + THREADS_PER_BLOCK) + (loc_id_y + THREADS_PER_BLOCK) * (s_w)] = 
        read_imagef(bayer_in, (int2)(ii - 4 + THREADS_PER_BLOCK, jj - 4 + THREADS_PER_BLOCK)).x* 65535.0f;
    }
    barrier(CLK_LOCAL_MEM_FENCE);

}


inline void
demosaic_dfpd(local const uint16_t * bayer, int bayer_pattern,
    local uint16_t * R, local uint16_t * B, local uint16_t * G_v, local uint16_t * G_h,
    local float * D_v, local float * D_h, int w, int h, int s_w)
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
kernel void dfpd_demosaic_image_image_avalue_kernel(
    read_only image2d_t bayer_in,
    write_only image2d_t rgb_out,
     int bayer_pattern, int w, int h)
{
    
    int ii = get_global_id(0);//blockDim.x * blockIdx.x + threadIdx.x;
    int jj = get_global_id(1);

    //if (ii == 0 && jj == 0)
    //    printf(" %d %d %d\n", bayer_pattern, w, h);
    
    local uint16_t bayer[(THREADS_PER_BLOCK + 8) * (THREADS_PER_BLOCK + 8)];
    local uint16_t G_h[(THREADS_PER_BLOCK + 8) * (THREADS_PER_BLOCK + 8)];
    local float D_h[(THREADS_PER_BLOCK + 8) * (THREADS_PER_BLOCK + 8)];
    local float D_v[(THREADS_PER_BLOCK + 8) * (THREADS_PER_BLOCK + 8)];
    local uint16_t G_v[(THREADS_PER_BLOCK + 8) * (THREADS_PER_BLOCK + 8)];
    local uint16_t R[(THREADS_PER_BLOCK + 8) * (THREADS_PER_BLOCK + 8)];
    local uint16_t B[(THREADS_PER_BLOCK + 8) * (THREADS_PER_BLOCK + 8)];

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
        write_imagef(rgb_out,
            (int2)(ii, jj) ,
            (float4)(
                R[i + j * s_w] / 65535.0f, 
                G_v[i + j * s_w] / 65535.0f, 
                B[i + j * s_w] / 65535.0f,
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

