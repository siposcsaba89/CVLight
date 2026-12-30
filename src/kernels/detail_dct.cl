// Removes noise from overlapping blocks of 8 x 8 pixels. Each group writes 32 x 32 pixels.
#define AREA 32
#define BLOCK 8
#define STEP 2
#define PHASES 4 // blocks that are this many steps apart do not overlap
#define POSITIONS 19 // of the blocks that touch the area, in one direction
#define SIDE 44 // of the area with these blocks
#define FIRST -6
#define WORKERS 32

#define C1 0.4903926402f
#define C2 0.4619397663f
#define C3 0.4157348062f
#define C5 0.2777851165f
#define C6 0.1913417162f
#define C7 0.0975451610f
#define ROOT 0.3535533906f

constant sampler_t SAMPLER = CLK_NORMALIZED_COORDS_FALSE | CLK_ADDRESS_CLAMP_TO_EDGE | CLK_FILTER_NEAREST;

typedef struct
{
    float4 l[8];
    float4 r[8];
} Block;

#define FORWARD(x) \
{ \
    const float4 s0 = x[0] + x[7], s1 = x[1] + x[6], s2 = x[2] + x[5], s3 = x[3] + x[4]; \
    const float4 d0 = x[0] - x[7], d1 = x[1] - x[6], d2 = x[2] - x[5], d3 = x[3] - x[4]; \
    const float4 a0 = s0 + s3, a1 = s1 + s2, a2 = s1 - s2, a3 = s0 - s3; \
    x[0] = (a0 + a1) * ROOT; \
    x[4] = (a0 - a1) * ROOT; \
    x[2] = a3 * C2 + a2 * C6; \
    x[6] = a3 * C6 - a2 * C2; \
    x[1] = d0 * C1 + d1 * C3 + d2 * C5 + d3 * C7; \
    x[3] = d0 * C3 - d1 * C7 - d2 * C1 - d3 * C5; \
    x[5] = d0 * C5 - d1 * C1 + d2 * C7 + d3 * C3; \
    x[7] = d0 * C7 - d1 * C5 + d2 * C3 - d3 * C1; \
}

#define INVERSE(x) \
{ \
    const float4 e0 = (x[0] + x[4]) * ROOT, e1 = (x[0] - x[4]) * ROOT; \
    const float4 e2 = x[2] * C2 + x[6] * C6, e3 = x[2] * C6 - x[6] * C2; \
    const float4 o0 = x[1] * C1 + x[3] * C3 + x[5] * C5 + x[7] * C7; \
    const float4 o1 = x[1] * C3 - x[3] * C7 - x[5] * C1 - x[7] * C5; \
    const float4 o2 = x[1] * C5 - x[3] * C1 + x[5] * C7 + x[7] * C3; \
    const float4 o3 = x[1] * C7 - x[3] * C5 + x[5] * C3 - x[7] * C1; \
    const float4 b0 = e0 + e2, b1 = e1 + e3, b2 = e1 - e3, b3 = e0 - e2; \
    x[0] = b0 + o0; \
    x[7] = b0 - o0; \
    x[1] = b1 + o1; \
    x[6] = b1 - o1; \
    x[2] = b2 + o2; \
    x[5] = b2 - o2; \
    x[3] = b3 + o3; \
    x[4] = b3 - o3; \
}

#define TRANSPOSE4(a, i, b, j) \
{ \
    const float4 p0 = a[i], p1 = a[i + 1], p2 = a[i + 2], p3 = a[i + 3]; \
    const float4 q0 = b[j], q1 = b[j + 1], q2 = b[j + 2], q3 = b[j + 3]; \
    b[j] = (float4)(p0.x, p1.x, p2.x, p3.x); \
    b[j + 1] = (float4)(p0.y, p1.y, p2.y, p3.y); \
    b[j + 2] = (float4)(p0.z, p1.z, p2.z, p3.z); \
    b[j + 3] = (float4)(p0.w, p1.w, p2.w, p3.w); \
    a[i] = (float4)(q0.x, q1.x, q2.x, q3.x); \
    a[i + 1] = (float4)(q0.y, q1.y, q2.y, q3.y); \
    a[i + 2] = (float4)(q0.z, q1.z, q2.z, q3.z); \
    a[i + 3] = (float4)(q0.w, q1.w, q2.w, q3.w); \
}

#define TRANSPOSE_DIAGONAL(a, i) \
{ \
    const float4 p0 = a[i], p1 = a[i + 1], p2 = a[i + 2], p3 = a[i + 3]; \
    a[i] = (float4)(p0.x, p1.x, p2.x, p3.x); \
    a[i + 1] = (float4)(p0.y, p1.y, p2.y, p3.y); \
    a[i + 2] = (float4)(p0.z, p1.z, p2.z, p3.z); \
    a[i + 3] = (float4)(p0.w, p1.w, p2.w, p3.w); \
}

#define TRANSPOSE(b) \
    TRANSPOSE_DIAGONAL(b.l, 0) \
    TRANSPOSE_DIAGONAL(b.r, 4) \
    TRANSPOSE4(b.r, 0, b.l, 4)

#define PIXEL(image, column, row) read_imagef(image, SAMPLER, (int2)(column, row)).x
#define BOTH(column, row) read_imagef(pilot, SAMPLER, (int2)(column, row)).xy

#define LOAD_ROW(b, image, i) \
    b.l[i] = (float4)(PIXEL(image, x, y + i), PIXEL(image, x + 1, y + i), PIXEL(image, x + 2, y + i), PIXEL(image, x + 3, y + i)); \
    b.r[i] = (float4)(PIXEL(image, x + 4, y + i), PIXEL(image, x + 5, y + i), PIXEL(image, x + 6, y + i), PIXEL(image, x + 7, y + i));

#define ALL_ROWS(DO) DO(0) DO(1) DO(2) DO(3) DO(4) DO(5) DO(6) DO(7)

/// table: the variance of each coefficient of flat noise with the variance 1, then the same with the weights of the limit.
/// Both are transposed, because the block is. Reading it from the global memory for each block took a third of the time.
/// The first pass writes its estimate and the input. For the second one this image is the pilot.
__attribute__((always_inline))
inline void cleanBlocks(read_only image2d_t input, read_only image2d_t variance, read_only image2d_t pilot, write_only image2d_t output,
    global const float * table, const int table_start, const float limit, const int with_pilot, local float2 * sums, local float4 * limits)
{
    const int id = get_local_id(0);
    const int2 origin = (int2)(get_group_id(0), get_group_id(1)) * AREA + FIRST;
    for (int i = id; i < SIDE * SIDE; i += WORKERS)
    {
        sums[i] = 0.0f;
    }
    limits[id] = vload4(id, table + table_start);
    barrier(CLK_LOCAL_MEM_FENCE);

    const float window[8] = {0.3420201433f, 0.6427876097f, 0.8660254038f, 0.9848077530f, 0.9848077530f, 0.8660254038f,
        0.6427876097f, 0.3420201433f};
    for (int phase = 0; phase < PHASES * PHASES; ++phase)
    {
        if (!with_pilot && (phase & (1 | PHASES)))
            continue; // the first pass only makes an estimate, every second block is enough
        const int column = phase % PHASES + id % 5 * PHASES;
        const int row = phase / PHASES + id / 5 * PHASES;
        if (id < 25 && column < POSITIONS && row < POSITIONS)
        {
            const int x = origin.x + column * STEP;
            const int y = origin.y + row * STEP;
            const float noise = 0.25f * (PIXEL(variance, x + 2, y + 2) + PIXEL(variance, x + 5, y + 2) +
                PIXEL(variance, x + 2, y + 5) + PIXEL(variance, x + 5, y + 5));
            Block b;
            Block p;
            if (with_pilot)
            {
#define LOAD_BOTH(i) \
                { \
                    const float2 c0 = BOTH(x, y + i), c1 = BOTH(x + 1, y + i), c2 = BOTH(x + 2, y + i), c3 = BOTH(x + 3, y + i); \
                    const float2 c4 = BOTH(x + 4, y + i), c5 = BOTH(x + 5, y + i), c6 = BOTH(x + 6, y + i), c7 = BOTH(x + 7, y + i); \
                    p.l[i] = (float4)(c0.x, c1.x, c2.x, c3.x); \
                    p.r[i] = (float4)(c4.x, c5.x, c6.x, c7.x); \
                    b.l[i] = (float4)(c0.y, c1.y, c2.y, c3.y); \
                    b.r[i] = (float4)(c4.y, c5.y, c6.y, c7.y); \
                }
                ALL_ROWS(LOAD_BOTH)
            }
            else
            {
#define LOAD(i) LOAD_ROW(b, input, i)
                ALL_ROWS(LOAD)
            }
            FORWARD(b.l)
            FORWARD(b.r)
            TRANSPOSE(b)
            FORWARD(b.l)
            FORWARD(b.r)
            const float mean = b.l[0].x;
            float energy = 0.0f;
            if (with_pilot)
            {
                FORWARD(p.l)
                FORWARD(p.r)
                TRANSPOSE(p)
                FORWARD(p.l)
                FORWARD(p.r)
#define WIENER(i) \
                { \
                    const float4 ql = p.l[i] * p.l[i], qr = p.r[i] * p.r[i]; \
                    const float4 gl = ql / (ql + limit * noise * limits[2 * i + 16] + 1e-14f); \
                    const float4 gr = qr / (qr + limit * noise * limits[2 * i + 17] + 1e-14f); \
                    b.l[i] *= gl; \
                    b.r[i] *= gr; \
                    energy += dot(gl * gl, limits[2 * i]) + dot(gr * gr, limits[2 * i + 1]); \
                    if (i == 0) \
                        energy += (1.0f - gl.x * gl.x) * limits[0].x; \
                }
                ALL_ROWS(WIENER)
            }
            else
            {
#define THRESHOLD(i) \
                { \
                    const float4 gl = select((float4)(0.0f), (float4)(1.0f), \
                        b.l[i] * b.l[i] > limit * noise * limits[2 * i + 16]); \
                    const float4 gr = select((float4)(0.0f), (float4)(1.0f), \
                        b.r[i] * b.r[i] > limit * noise * limits[2 * i + 17]); \
                    b.l[i] *= gl; \
                    b.r[i] *= gr; \
                    energy += dot(gl, limits[2 * i]) + dot(gr, limits[2 * i + 1]); \
                    if (i == 0) \
                        energy += (1.0f - gl.x) * limits[0].x; \
                }
                ALL_ROWS(THRESHOLD)
            }
            b.l[0].x = mean;
            INVERSE(b.l)
            INVERSE(b.r)
            TRANSPOSE(b)
            INVERSE(b.l)
            INVERSE(b.r)
            const float weight = 1.0f / (1e-3f + energy);
            const float4 window_l = (float4)(window[0], window[1], window[2], window[3]);
            const float4 window_r = window_l.wzyx;
#define ADD(i) \
            { \
                const int at = (row * STEP + i) * SIDE + column * STEP; \
                const float4 wl = weight * window[i] * window_l, wr = weight * window[i] * window_r; \
                const float4 vl = b.l[i] * wl, vr = b.r[i] * wr; \
                sums[at + 0] += (float2)(vl.x, wl.x); \
                sums[at + 1] += (float2)(vl.y, wl.y); \
                sums[at + 2] += (float2)(vl.z, wl.z); \
                sums[at + 3] += (float2)(vl.w, wl.w); \
                sums[at + 4] += (float2)(vr.x, wr.x); \
                sums[at + 5] += (float2)(vr.y, wr.y); \
                sums[at + 6] += (float2)(vr.z, wr.z); \
                sums[at + 7] += (float2)(vr.w, wr.w); \
            }
            ALL_ROWS(ADD)
        }
        barrier(CLK_LOCAL_MEM_FENCE);
    }

    const int2 size = get_image_dim(output);
    for (int i = id; i < AREA * AREA; i += WORKERS)
    {
        const int2 place = (int2)(i % AREA, i / AREA);
        const int2 target = origin - FIRST + place;
        const int at = (place.y - FIRST) * SIDE + place.x - FIRST;
        if (target.x < size.x && target.y < size.y)
            write_imagef(output, target, (float4)(sums[at].x / sums[at].y, with_pilot ? 0.0f : PIXEL(input, target.x, target.y), 0.0f, 0.0f));
    }
}

// Two kernels, because one for both passes keeps the numbers of both in registers. Chips of Intel have too few for that.
#define ARGUMENTS read_only image2d_t input, read_only image2d_t variance, read_only image2d_t pilot, write_only image2d_t output, \
    global const float * table, int table_start, float limit
#define PASS(with_pilot) \
{ \
    local float2 sums[SIDE * SIDE]; \
    local float4 limits[WORKERS]; \
    cleanBlocks(input, variance, pilot, output, table, table_start, limit, with_pilot, sums, limits); \
}

kernel __attribute__((reqd_work_group_size(WORKERS, 1, 1)))
void detail_dct_first(ARGUMENTS)
PASS(0)

kernel __attribute__((reqd_work_group_size(WORKERS, 1, 1)))
void detail_dct_second(ARGUMENTS)
PASS(1)
