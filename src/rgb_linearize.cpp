#include "CVLight/rgb_linearize.h"
#include <napalm/gen/programs/demosaic_dfpd.h>
#include <napalm/gen/programs/demosaic_xtrans.h>
#include <napalm/gen/programs/linearize.h>
#include "xtrans_table.h"
namespace cvl
{
    namespace
    {
        float blackLevel(const color::LinearizationInfo & info)
        {
            return info.black_level + info.black_delta_h + info.black_delta_v;
        }
    }

    float keptBlack(const color::LinearizationInfo & info)
    {
        return blackLevel(info) / info.white_level;
    }

    class RGBLinearize::Private
    {
    public:
        Private(napalm::Context & ctx):
            demosaic(*napalm::ProgramStore::create(&ctx)),
            demosaic_xtrans(*napalm::ProgramStore::create(&ctx)),
            linearize(*napalm::ProgramStore::create(&ctx))
        {
        }
        napalm::gen::demosaic_dfpd demosaic;
        napalm::gen::demosaic_xtrans demosaic_xtrans;
        napalm::gen::linearize linearize;
    };

    RGBLinearize::RGBLinearize(napalm::Context & ctx) :
        m_private(new Private(ctx))
    {
    }

    RGBLinearize::~RGBLinearize()
    {
    }

    void RGBLinearize::linearize(
        const napalm::Img * input, 
        napalm::Img * linearized_out, 
        const color::LinearizationInfo & linearize_info, 
        napalm::Buffer * lut, 
        bool keep_black,
        int32_t device_queue_id)
    {
        float black_level = keep_black ? 0.0f : blackLevel(linearize_info);
        float scale = 
            1.0f / (linearize_info.white_level - black_level);

        black_level *= scale;
        int bit_size = napalm::bitSize(input->format.data_type);
        int32_t max_val = ((1 << bit_size) - 1);
        scale *= max_val;

        int32_t w = linearize_info.active_area.w;
        int32_t h = linearize_info.active_area.h;
        const int loc_size_x = 16;
        const int loc_size_y = 16;

        if (lut)
        {
            m_private->linearize("linearize_with_lut")(device_queue_id,
                napalm::ImgRegion(w, h).getBlocks(loc_size_x, loc_size_y),
                napalm::ImgRegion(loc_size_x, loc_size_y),
                input, linearized_out, black_level, scale,
                lut,
                int32_t(linearize_info.linearization_table.size()),
                linearize_info.active_area.x, linearize_info.active_area.y,
                linearize_info.active_area.w, linearize_info.active_area.h,
                max_val);
        }
        else
        {
            m_private->linearize("linearize")(0,
                napalm::ImgRegion(w, h).getBlocks(loc_size_x, loc_size_y),
                napalm::ImgRegion(loc_size_x, loc_size_y),
                input, linearized_out, black_level, scale,
                linearize_info.active_area.x, linearize_info.active_area.y,
                linearize_info.active_area.w, linearize_info.active_area.h);
        }
    }

    void RGBLinearize::linearize(const napalm::Buffer & samples, size_t first_byte, int32_t samples_per_row,
        napalm::Img & linearized_out, const color::LinearizationInfo & info, napalm::Buffer * lut, bool keep_black)
    {
        const float black = keep_black ? 0.0f : blackLevel(info);
        const float scale = 1.0f / (info.white_level - black);
        const color::Rect2i & area = info.active_area;
        const napalm::ImgRegion block(16, 16);
        const napalm::ImgRegion blocks = napalm::ImgRegion(area.w, area.h).getBlocks(block);
        const int32_t first = int32_t(first_byte / sizeof(uint16_t));
        if (lut)
            m_private->linearize("linearize_samples_with_lut")(0, blocks, block, samples, &linearized_out, first, samples_per_row,
                black * scale, scale * 65535, lut, int32_t(info.linearization_table.size()), area.x, area.y, area.w, area.h);
        else
            m_private->linearize("linearize_samples")(0, blocks, block, samples, &linearized_out, first, samples_per_row,
                black * scale, scale * 65535, area.x, area.y, area.w, area.h);
    }

    void RGBLinearize::demosaic(
        napalm::Img * linearized_in, 
        napalm::Img * linear_rgb__out, 
        const color::MosaicInfo & mosaic_info, 
        const DemosaicSettings & settings,
        int32_t device_queue_id)
    {
        int32_t w = linear_rgb__out->img_size.x;
        int32_t h = linear_rgb__out->img_size.y;
        constexpr int loc_size_x = 16;
        constexpr int loc_size_y = 16;

        const auto run = [&](auto && kernel, auto... pattern)
        {
            kernel(
                device_queue_id,
                napalm::ImgRegion(w, h).getBlocks(loc_size_x, loc_size_y),
                napalm::ImgRegion(loc_size_x, loc_size_y),
                linearized_in,
                linear_rgb__out,
                pattern...,
                w,
                h,
                settings.black,
                settings.white,
                settings.brightest,
                settings.multipliers[0],
                settings.multipliers[1],
                settings.multipliers[2],
                settings.lowest,
                settings.highest);
        };
        if (mosaic_info.pattern == color::MosaicInfo::PATTERN_XTRANS)
        {
            const auto table = xtransTable(mosaic_info);
            run(m_private->demosaic_xtrans("demosaic_xtrans"), table[0], table[1], table[2]);
        }
        else
            run(m_private->demosaic("dfpd_demosaic_image_image_avalue_kernel"), int32_t(mosaic_info.pattern));
    }

}
