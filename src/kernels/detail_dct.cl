// Removes noise from overlapping blocks of 8 x 8 pixels. The first kernel of a pass writes the clean blocks into a buffer, the second one
// adds up the blocks over each square of 2 x 2 pixels. This needs neither much local memory nor waiting for other workers.
#define BLOCK 8
#define STEP 2
#define GROUP 16 // blocks in each direction
#define WORKERS_X 8
#define WORKERS_Y 4
#define WORKERS (WORKERS_X * WORKERS_Y)
#define SQUARES 4 // in a block, in one direction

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

#define FORWARD(TYPE, x) \
{ \
    const TYPE s0 = x[0] + x[7], s1 = x[1] + x[6], s2 = x[2] + x[5], s3 = x[3] + x[4]; \
    const TYPE d0 = x[0] - x[7], d1 = x[1] - x[6], d2 = x[2] - x[5], d3 = x[3] - x[4]; \
    const TYPE a0 = s0 + s3, a1 = s1 + s2, a2 = s1 - s2, a3 = s0 - s3; \
    x[0] = (a0 + a1) * ROOT; \
    x[4] = (a0 - a1) * ROOT; \
    x[2] = a3 * C2 + a2 * C6; \
    x[6] = a3 * C6 - a2 * C2; \
    x[1] = d0 * C1 + d1 * C3 + d2 * C5 + d3 * C7; \
    x[3] = d0 * C3 - d1 * C7 - d2 * C1 - d3 * C5; \
    x[5] = d0 * C5 - d1 * C1 + d2 * C7 + d3 * C3; \
    x[7] = d0 * C7 - d1 * C5 + d2 * C3 - d3 * C1; \
}

#define INVERSE(TYPE, x) \
{ \
    const TYPE e0 = (x[0] + x[4]) * ROOT, e1 = (x[0] - x[4]) * ROOT; \
    const TYPE e2 = x[2] * C2 + x[6] * C6, e3 = x[2] * C6 - x[6] * C2; \
    const TYPE o0 = x[1] * C1 + x[3] * C3 + x[5] * C5 + x[7] * C7; \
    const TYPE o1 = x[1] * C3 - x[3] * C7 - x[5] * C1 - x[7] * C5; \
    const TYPE o2 = x[1] * C5 - x[3] * C1 + x[5] * C7 + x[7] * C3; \
    const TYPE o3 = x[1] * C7 - x[3] * C5 + x[5] * C3 - x[7] * C1; \
    const TYPE b0 = e0 + e2, b1 = e1 + e3, b2 = e1 - e3, b3 = e0 - e2; \
    x[0] = b0 + o0; \
    x[7] = b0 - o0; \
    x[1] = b1 + o1; \
    x[6] = b1 - o1; \
    x[2] = b2 + o2; \
    x[5] = b2 - o2; \
    x[3] = b3 + o3; \
    x[4] = b3 - o3; \
}

#define PIXEL(image, column, row) read_imagef(image, SAMPLER, (int2)(column, row)).x
/// The same with other coordinates. Otherwise compilers keep the 64 places in registers from the first image to the second.
#define CENTRE(image, column, row) read_imagef(image, SAMPLER, (float2)((column) + 0.5f, (row) + 0.5f)).x

// Each row is transformed as soon as it is read: until then every pixel takes four registers on older chips of Intel.
#define READ_ROW(block, READ, image, i) \
{ \
    float c[8] = {READ(image, x, y + i), READ(image, x + 1, y + i), READ(image, x + 2, y + i), READ(image, x + 3, y + i), \
        READ(image, x + 4, y + i), READ(image, x + 5, y + i), READ(image, x + 6, y + i), READ(image, x + 7, y + i)}; \
    FORWARD(float, c) \
    block.l[i] = (float4)(c[0], c[1], c[2], c[3]); \
    block.r[i] = (float4)(c[4], c[5], c[6], c[7]); \
}

#define FINISH_ROW(block, i) \
{ \
    float c[8] = {block.l[i].x, block.l[i].y, block.l[i].z, block.l[i].w, block.r[i].x, block.r[i].y, block.r[i].z, block.r[i].w}; \
    INVERSE(float, c) \
    block.l[i] = (float4)(c[0], c[1], c[2], c[3]); \
    block.r[i] = (float4)(c[4], c[5], c[6], c[7]); \
}

#define READ_PILOT(i) READ_ROW(p, CENTRE, pilot, i)
#define READ_INPUT(i) READ_ROW(b, PIXEL, input, i)
#define ALL_ROWS(DO) DO(0) DO(1) DO(2) DO(3) DO(4) DO(5) DO(6) DO(7)

/// table: the variance of each coefficient of flat noise with the variance 1, then the same with the weights of the limit.
/// Reading it from the global memory for each block took a third of the time.
/// The pilot is the estimate of the first pass.
__attribute__((always_inline))
inline void cleanBlocks(read_only image2d_t input, read_only image2d_t variance, read_only image2d_t pilot, global float4 * squares,
    global float * weights, global const float * table, const int table_start, const float limit, const int edge, const int columns,
    const int rows, const int with_pilot, local float4 * limits)
{
    const int id = get_local_id(1) * WORKERS_X + get_local_id(0);
    limits[id] = vload4(id, table + table_start);
    barrier(CLK_LOCAL_MEM_FENCE);

    const int2 first = (int2)(get_group_id(0), get_group_id(1)) * GROUP + (int2)(get_local_id(0), get_local_id(1));
    for (int turn = 0; turn < GROUP * GROUP / WORKERS; ++turn)
    {
        const int column = first.x + turn % (GROUP / WORKERS_X) * WORKERS_X;
        const int row = first.y + turn / (GROUP / WORKERS_X) * WORKERS_Y;
        if (column < columns && row < rows)
        {
            const int step = with_pilot ? STEP : 2 * STEP; // the first pass only makes an estimate, every second block is enough
            const int x = edge - BLOCK + STEP + column * step;
            const int y = edge - BLOCK + STEP + row * step;
            const float noise = 0.25f * (PIXEL(variance, x + 2, y + 2) + PIXEL(variance, x + 5, y + 2) +
                PIXEL(variance, x + 2, y + 5) + PIXEL(variance, x + 5, y + 5));
            Block b;
            float energy = 0.0f;
            if (with_pilot)
            {
                Block p;
                ALL_ROWS(READ_PILOT)
                FORWARD(float4, p.l)
                FORWARD(float4, p.r)
#define SHARE(i) \
                { \
                    const float4 ql = p.l[i] * p.l[i], qr = p.r[i] * p.r[i]; \
                    p.l[i] = native_divide(ql, ql + limit * noise * limits[2 * i + 16] + 1e-14f); \
                    p.r[i] = native_divide(qr, qr + limit * noise * limits[2 * i + 17] + 1e-14f); \
                    if (i == 0) \
                        p.l[0].x = 1.0f; \
                    energy += dot(p.l[i] * p.l[i], limits[2 * i]) + dot(p.r[i] * p.r[i], limits[2 * i + 1]); \
                }
                ALL_ROWS(SHARE)
                ALL_ROWS(READ_INPUT)
#define APPLY_LEFT(i) b.l[i] *= p.l[i];
#define APPLY_RIGHT(i) b.r[i] *= p.r[i];
                FORWARD(float4, b.l)
                ALL_ROWS(APPLY_LEFT)
                FORWARD(float4, b.r)
                ALL_ROWS(APPLY_RIGHT)
            }
            else
            {
                ALL_ROWS(READ_INPUT)
                FORWARD(float4, b.l)
                FORWARD(float4, b.r)
#define THRESHOLD(i) \
                { \
                    float4 gl = select((float4)(0.0f), (float4)(1.0f), \
                        b.l[i] * b.l[i] > limit * noise * limits[2 * i + 16]); \
                    const float4 gr = select((float4)(0.0f), (float4)(1.0f), \
                        b.r[i] * b.r[i] > limit * noise * limits[2 * i + 17]); \
                    if (i == 0) \
                        gl.x = 1.0f; \
                    b.l[i] *= gl; \
                    b.r[i] *= gr; \
                    energy += dot(gl, limits[2 * i]) + dot(gr, limits[2 * i + 1]); \
                }
                ALL_ROWS(THRESHOLD)
            }
            INVERSE(float4, b.l)
            INVERSE(float4, b.r)
            const int all = columns * rows;
            const int index = row * columns + column;
            weights[index] = 1.0f / (1e-3f + energy);
#define STORE_ROWS(j) \
            FINISH_ROW(b, 2 * j) \
            FINISH_ROW(b, 2 * j + 1) \
            squares[(4 * j + 0) * all + index] = (float4)(b.l[2 * j].xy, b.l[2 * j + 1].xy); \
            squares[(4 * j + 1) * all + index] = (float4)(b.l[2 * j].zw, b.l[2 * j + 1].zw); \
            squares[(4 * j + 2) * all + index] = (float4)(b.r[2 * j].xy, b.r[2 * j + 1].xy); \
            squares[(4 * j + 3) * all + index] = (float4)(b.r[2 * j].zw, b.r[2 * j + 1].zw);
            STORE_ROWS(0) STORE_ROWS(1) STORE_ROWS(2) STORE_ROWS(3)
        }
    }
}

/// Not an array, see componentOf() in detail.cl.
inline float2 window(int square)
{
    const float2 outer = (float2)(0.3420201433f, 0.6427876097f), inner = (float2)(0.8660254038f, 0.9848077530f);
    return square == 0 ? outer : square == 1 ? inner : square == 2 ? inner.yx : outer.yx;
}

__attribute__((always_inline))
inline void addBlocks(global const float4 * squares, global const float * weights, write_only image2d_t output,
    const int edge, const int columns, const int rows, const int with_pilot)
{
    const int2 place = (int2)(get_global_id(0), get_global_id(1));
    const int2 size = get_image_dim(output);
    const int2 target = edge + 2 * place;
    if (any(target >= size - edge))
        return;
    const int all = columns * rows;
    const int step = with_pilot ? 1 : 2;
    const int2 start = with_pilot ? (int2)(0, 0) : (place + 1) & 1;
    float4 sum = 0.0f, total = 0.0f;
    for (int j = start.y; j < SQUARES; j += step)
    {
        for (int i = start.x; i < SQUARES; i += step)
        {
            const int2 block = (place + SQUARES - 1 - (int2)(i, j)) / step;
            const int index = block.y * columns + block.x;
            const float2 across = window(i), down = window(j);
            const float4 weight = weights[index] * (float4)(across * down.x, across * down.y);
            sum += weight * squares[(j * SQUARES + i) * all + index];
            total += weight;
        }
    }
    sum /= total;
    write_imagef(output, target, sum.x);
    write_imagef(output, target + (int2)(1, 0), sum.y);
    write_imagef(output, target + (int2)(0, 1), sum.z);
    write_imagef(output, target + (int2)(1, 1), sum.w);
}

// Two kernels, because one for both passes keeps the numbers of both in registers. Chips of Intel have too few for that.
#define CLEAN(name, with_pilot) \
kernel __attribute__((reqd_work_group_size(WORKERS_X, WORKERS_Y, 1))) \
void name(read_only image2d_t input, read_only image2d_t variance, read_only image2d_t pilot, global float4 * squares, \
    global float * weights, global const float * table, int table_start, float limit, int edge, int columns, int rows) \
{ \
    local float4 limits[WORKERS]; \
    cleanBlocks(input, variance, pilot, squares, weights, table, table_start, limit, edge, columns, rows, with_pilot, limits); \
}

#define ADD(name, with_pilot) \
kernel void name(global const float4 * squares, global const float * weights, write_only image2d_t output, \
    int edge, int columns, int rows) \
{ \
    addBlocks(squares, weights, output, edge, columns, rows, with_pilot); \
}

CLEAN(detail_dct_first, 0)
CLEAN(detail_dct_second, 1)
ADD(detail_dct_add_first, 0)
ADD(detail_dct_add_second, 1)
