#include "rounding.h"

#pragma OPENCL EXTENSION cl_khr_local_int32_base_atomics : enable

//
// sum partial histogram results into final histogram bins
//
// num_groups is the number of work-groups used to compute partial histograms.
// partial_histogram is an array of num_groups * (257 * 3 * 32-bits/entry) entries
// we store 257 Red bins, followed by 257 Green bins and then the 257 Blue bins.
//
// final summed results are returned in histogram.
//
kernel
void histogram_sum_partial_results_fp(global uint *partial_histogram, int num_groups, global uint *histogram)
{
    int     tid = (int)get_global_id(0);
    int     group_id = (int)get_group_id(0);
    int     group_indx;
    int     n = num_groups;
    uint    tmp_histogram, tmp_histogram_first;

    int     first_workitem_not_in_first_group = ((get_local_id(0) == 0) && group_id);
    
    tid += group_id;
    int     tid_first = tid - 1;
    if (first_workitem_not_in_first_group)
        tmp_histogram_first = partial_histogram[tid_first];
    
    tmp_histogram = partial_histogram[tid];
    
    group_indx = 257*3;
    while (--n > 0)
    {
        if (first_workitem_not_in_first_group)
            tmp_histogram_first += partial_histogram[tid_first];
            
        tmp_histogram += partial_histogram[group_indx+tid];
        group_indx += 257*3;
    }
    
    if (first_workitem_not_in_first_group)
        histogram[tid_first] = tmp_histogram_first;
    histogram[tid] = tmp_histogram;
}


//
// this kernel takes a RGBA 32-bit or 16-bit FP / channel input image and produces a partial histogram.
// the kernel is executed over multiple work-groups.  for each work-group a partial histogram is generated
// partial_histogram is an array of num_groups * (257 * 3 * 32-bits/entry) entries
// we store 257 Red bins, followed by 257 Green bins and then the 257 Blue bins.
//
kernel
void histogram_image_rgba_fp(image2d_t img, int num_pixels_per_workitem, global uint *histogram)
{
    int     local_size = (int)get_local_size(0) * (int)get_local_size(1);
    int     image_width = get_image_width(img);
    int     image_height = get_image_height(img);
    int     group_indx = mad24((int)get_group_id(1), (int)get_num_groups(0), (int)get_group_id(0)) * 257 * 3;
    int     x = get_global_id(0);
    int     y = get_global_id(1);
    
    local uint  tmp_histogram[257 * 3];
        
    int     tid = mad24((int)get_local_id(1), (int)get_local_size(0), (int)get_local_id(0));
    int     j = 257 * 3;
    int     indx = 0;
    
    // clear the local buffer that will generate the partial histogram
    do
    {
        if (tid < j)
            tmp_histogram[indx+tid] = 0;

        j -= local_size;
        indx += local_size;
    } while (j > 0);
    
    barrier(CLK_LOCAL_MEM_FENCE);
    
    int     i, idx;
    for (i=0, idx=x; i<num_pixels_per_workitem; i++, idx+=get_global_size(0))
    {
        if ((idx < image_width) && (y < image_height))
        {                
            float4 clr = read_imagef(img,
                (int2)(idx, y));
    
            ushort   indx;
            indx = convert_ushort_sat(min(clr.x, 1.0f) * 256.0f);
            atom_inc(&tmp_histogram[indx]);

            indx = convert_ushort_sat(min(clr.y, 1.0f) * 256.0f);
            atom_inc(&tmp_histogram[257+indx]);

            indx = convert_ushort_sat(min(clr.z, 1.0f) * 256.0f);
            atom_inc(&tmp_histogram[514+indx]);
        }
    }
    
    barrier(CLK_LOCAL_MEM_FENCE);

    // copy the partial histogram to appropriate location in histogram given by group_indx
    if (local_size >= (257 * 3))
    {
        if (tid < (257 * 3))
            histogram[group_indx + tid] = tmp_histogram[tid];
    }
    else
    {
        j = 257 * 3;
        indx = 0;
        do 
        {
            if (tid < j)
                histogram[group_indx + indx + tid] = tmp_histogram[indx + tid];
                
            j -= local_size;
            indx += local_size;
        } while (j > 0);
    }
}


/***************************************************************************************************************/

//
// sum partial histogram results into final histogram bins
//
// num_groups is the number of work-groups used to compute partial histograms.
// partial_histogram is an array of num_groups * (256 * 3 * 32-bits/entry) entries
// we store 256 Red bins, followed by 256 Green bins and then the 256 Blue bins.
//
// final summed results are returned in histogram.
//
kernel
void histogram_sum_partial_results_unorm8(global uint *partial_histogram, int num_groups, global uint *histogram)
{
    int     tid = (int)get_global_id(0);
    int     group_indx;
    int     n = num_groups;
    uint    tmp_histogram;

    tmp_histogram = partial_histogram[tid];
    
    group_indx = 256*3;
    while (--n > 0)
    {
        tmp_histogram += partial_histogram[group_indx + tid];
        group_indx += 256*3;
    }
    
    histogram[tid] = tmp_histogram;
}

//
// this kernel takes a RGBA 8-bit / channel input image and produces a partial histogram.
// the kernel is executed over multiple work-groups.  for each work-group a partial histogram is generated
// partial_histogram is an array of num_groups * (256 * 3 * 32-bits/entry) entries
// we store 256 Red bins, followed by 256 Green bins and then the 256 Blue bins.
//
kernel
void histogram_image_rgba_unorm8(image2d_t img, int num_pixels_per_workitem, global uint *histogram, int first_row, int rows, int picture_row)
{
    int     local_size = (int)get_local_size(0) * (int)get_local_size(1);
    int     image_width = get_image_width(img);
    int     group_indx = mad24((int)get_group_id(1), (int)get_num_groups(0), (int)get_group_id(0)) * 256 * 3;
    int     x = get_global_id(0);
    int     y = get_global_id(1);
    
    local uint  tmp_histogram[256 * 3];
        
    int     tid = mad24((int)get_local_id(1), (int)get_local_size(0), (int)get_local_id(0));
    int     j = 256 * 3;
    int     indx = 0;
    
    // clear the local buffer that will generate the partial histogram
    do
    {
        if (tid < j)
            tmp_histogram[indx+tid] = 0;

        j -= local_size;
        indx += local_size;
    } while (j > 0);
    
    barrier(CLK_LOCAL_MEM_FENCE);
    
    int     i, idx;
    for (i=0, idx=x; i<num_pixels_per_workitem; i++, idx+=get_global_size(0))
    {
        if ((idx < image_width) && (y < rows))
        {                
            float4 clr = read_imagef(img, 
                (int2)(idx, first_row + y));
    
            // no numbers of 8 bits, with which the driver of the Adreno 830 counts in the wrong channel
            const int3 bins = convert_int3(roundedTo8Bits(clr.xyz, (int2)(idx, picture_row + y)));
            atom_inc(&tmp_histogram[bins.x]);
            atom_inc(&tmp_histogram[256 + bins.y]);
            atom_inc(&tmp_histogram[512 + bins.z]);
        }
    }
    
    barrier(CLK_LOCAL_MEM_FENCE);

    // copy the partial histogram to appropriate location in histogram given by group_indx
    if (local_size >= (256 * 3))
    {
        if (tid < (256 * 3))
            histogram[group_indx + tid] = tmp_histogram[tid];
    }
    else
    {
        j = 256 * 3;
        indx = 0;
        do 
        {
            if (tid < j)
                histogram[group_indx + indx + tid] = tmp_histogram[indx + tid];
                
            j -= local_size;
            indx += local_size;
        } while (j > 0);
    }
}

// Adds the number of pixels with at least one channel that an 8-bit image shows as 255 when it is rounded. White can be
// a little less than 1 after the sRGB gamma.
kernel
void count_clipped(read_only image2d_t img, int num_pixels_per_workitem, global uint * count, int first_row, int rows, int picture_row)
{
    const int width = get_image_width(img);
    const int y = get_global_id(1);
    if (y >= rows)
        return;

    int clipped = 0;
    const int first = (int)get_global_id(0) * num_pixels_per_workitem;
    for (int x = first; x < min(first + num_pixels_per_workitem, width); ++x)
    {
        const float4 clr = read_imagef(img, (int2)(x, first_row + y));
        clipped += any(roundedTo8Bits(clr.xyz, (int2)(x, picture_row + y)) >= 255.0f) ? 1 : 0;
    }
    if (clipped > 0)
        atomic_add(count, (uint)clipped);
}
