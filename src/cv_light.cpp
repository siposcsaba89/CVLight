#include "../include/CVLight/cv_light.h"
#include <stdexcept>
#include <CVLight/cv_light.h>
#include <napalm/gen/programs/convolv.h>
#include <napalm/gen/programs/demosaic_dfpd.h>
#include <napalm/gen/programs/linearize.h>

namespace cvl
{

napalm::DataType toNapalm(color::SampleType type)
{
    switch (type)
    {
    case color::SampleType::UInt8: return napalm::DATA_TYPE_UNORM_INT8;
    case color::SampleType::UInt16: return napalm::DATA_TYPE_UNORM_INT16;
    }
    throw std::invalid_argument("unknown sample type");
}

void convolv(napalm::Context * ctx, const napalm::Buffer * input, napalm::Buffer * output,
    int width, int height, int channel_count, 
    const napalm::Buffer * kernel_data, int k_width, int k_height, int stream_idx)
{
    napalm::gen::convolv convolv(*napalm::ProgramStore::create(ctx));

    const int loc_size_x = 16;
    const int loc_size_y = 16;
    if (k_width == 3 && k_height == 3)
    {
        convolv("convolv_buff_3x3")(stream_idx,
            napalm::ImgRegion((width + loc_size_x - 1) / loc_size_x, (height + loc_size_y - 1) / loc_size_y),
            napalm::ImgRegion(loc_size_x, loc_size_y),
            input, output, width, height, channel_count, kernel_data);
    }
    else if (k_width == 5 && k_height == 5)
    {
        convolv("convolv_buff_5x5")(stream_idx,
            napalm::ImgRegion((width + loc_size_x - 1) / loc_size_x, (height + loc_size_y - 1) / loc_size_y),
            napalm::ImgRegion(loc_size_x, loc_size_y),
            input, output, width, height, channel_count, kernel_data);
    }
    else
    {
        convolv("convolv_buff_nxn")(stream_idx,
            napalm::ImgRegion((width + loc_size_x - 1) / loc_size_x, (height + loc_size_y - 1) / loc_size_y),
            napalm::ImgRegion(loc_size_x, loc_size_y),
            input, output, width, height, channel_count, kernel_data, k_width, k_height);
    }
}
void convolv(napalm::Context * ctx, const napalm::Img * input, napalm::Img * output, const napalm::Buffer * kernel_data, int k_width, int k_height, int stream_idx)
{
    napalm::gen::convolv convolv(*napalm::ProgramStore::create(ctx));
    int32_t w = output->img_size.x;
    int32_t h = output->img_size.y;
    const int loc_size_x = 16;
    const int loc_size_y = 16;
    if (k_width == 3 && k_height == 3)
    {
        convolv("convolv_img_3x3")(stream_idx,
            napalm::ImgRegion((w + loc_size_x - 1) / loc_size_x, 
            (h + loc_size_y - 1) / loc_size_y),
            napalm::ImgRegion(loc_size_x, loc_size_y),
            input, output, w, h, kernel_data);
    }
    else if (k_width == 5 && k_height == 5)
    {
        convolv("convolv_img_5x5")(stream_idx,
            napalm::ImgRegion((w + loc_size_x - 1) / loc_size_x, 
            (h + loc_size_y - 1) / loc_size_y),
            napalm::ImgRegion(loc_size_x, loc_size_y),
            input, output, w, h, kernel_data);
    }
    else
    {
        convolv("convolv_img_nxn")(stream_idx,
            napalm::ImgRegion((w + loc_size_x - 1) / loc_size_x, 
            (h + loc_size_y - 1) / loc_size_y),
            napalm::ImgRegion(loc_size_x, loc_size_y),
            input, output, w, h, kernel_data, k_width, k_height);
    }
}

// NOTE: the former cvl::demosaic() was removed: it had no callers and passed 23
// arguments to the 5-argument dfpd_demosaic_image_image_avalue_kernel. Demosaicing is
// done by cvl::RGBLinearize::demosaic (rgb_linearize.cpp).

void linerize(napalm::Context * ctx, const napalm::Img * input,
    napalm::Img * output,
    const color::LinearizationInfo & linearize_info,
    napalm::Buffer * lut)
{
    float black_level = linearize_info.black_delta_h + linearize_info.black_delta_v +
        linearize_info.black_level;
    float scale = 1.0f / (linearize_info.white_level - black_level);

    black_level *= scale;

    // the kernels read the raw image as UNORM, so rescale by the max code of the input
    // type (same as RGBLinearize::linearize)
    const int bit_size = napalm::bitSize(input->format.data_type);
    const int32_t max_val = ((1 << bit_size) - 1);
    scale *= max_val;

    napalm::gen::linearize linearize(*napalm::ProgramStore::create(ctx));
    int32_t w = linearize_info.active_area.w;
    int32_t h = linearize_info.active_area.h;
    const int loc_size_x = 16;
    const int loc_size_y = 16; 
    
    if (lut) 
    {
        linearize("linearize_with_lut")(0,
            napalm::ImgRegion(w, h).getBlocks(loc_size_x, loc_size_y),
            napalm::ImgRegion(loc_size_x, loc_size_y),
            input, output, black_level, scale,
            lut,
            int32_t(linearize_info.linearization_table.size()),
            linearize_info.active_area.x, linearize_info.active_area.y,
            linearize_info.active_area.w, linearize_info.active_area.h,
            max_val);

    }
    else
    {
        linearize("linearize")(0,
            napalm::ImgRegion(w, h).getBlocks(loc_size_x, loc_size_y),
            napalm::ImgRegion(loc_size_x, loc_size_y),
            input, output, black_level, scale,
            linearize_info.active_area.x, linearize_info.active_area.y,
            linearize_info.active_area.w, linearize_info.active_area.h);
    }
}
}

