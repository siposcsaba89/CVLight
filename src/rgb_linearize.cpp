#include "CVLight/rgb_linearize.h"
#include <napalm/gen/programs/demosaic_dfpd.h>
#include <napalm/gen/programs/demosaic_xtrans.h>
#include <napalm/gen/programs/linearize.h>
#include <color/levels.h>
#include "xtrans_table.h"
namespace cvl
{
    namespace
    {
        /// A clipped sample of every channel becomes at least 1.
        float scaleOf(const color::LinearizationInfo & info, float black)
        {
            return 1.0f / (info.white_level - color::largestOffset(info.black_offsets) - black);
        }

        std::unique_ptr<napalm::Buffer> offsetBuffer(napalm::Context & ctx, const color::LinearizationInfo & info, float scale)
        {
            const color::BlackOffsets & offsets = info.black_offsets;
            std::vector<float> values = offsets.pattern;
            values.insert(values.end(), offsets.columns.begin(), offsets.columns.end());
            values.resize(offsets.pattern.size() + info.active_area.w);
            values.insert(values.end(), offsets.rows.begin(), offsets.rows.end());
            values.resize(offsets.pattern.size() + info.active_area.w + info.active_area.h);
            for (float & value : values)
                value *= scale;
            std::unique_ptr<napalm::Buffer> buffer(ctx.createBuffer(values.size() * sizeof(float), napalm::MEM_FLAG_READ_ONLY));
            buffer->write(values.data());
            return buffer;
        }
    }

    class RGBLinearize::Private
    {
    public:
        Private(napalm::Context & ctx):
            ctx(ctx),
            demosaic(*napalm::ProgramStore::create(&ctx)),
            demosaic_xtrans(*napalm::ProgramStore::create(&ctx)),
            linearize(*napalm::ProgramStore::create(&ctx))
        {
        }
        napalm::Context & ctx;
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
        float black_level = keep_black ? 0.0f : linearize_info.black_level;
        float scale = scaleOf(linearize_info, black_level);
        const std::unique_ptr<napalm::Buffer> offsets = offsetBuffer(m_private->ctx, linearize_info, scale);
        const color::BlackOffsets & pattern = linearize_info.black_offsets;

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
                *offsets, pattern.pattern_columns, pattern.pattern_rows,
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
                *offsets, pattern.pattern_columns, pattern.pattern_rows,
                linearize_info.active_area.x, linearize_info.active_area.y,
                linearize_info.active_area.w, linearize_info.active_area.h);
        }
    }

    void RGBLinearize::linearize(const napalm::Buffer & samples, size_t first_byte, int32_t samples_per_row,
        napalm::Img & linearized_out, const color::LinearizationInfo & info, napalm::Buffer * lut, bool keep_black)
    {
        const float black = keep_black ? 0.0f : info.black_level;
        const float scale = scaleOf(info, black);
        const std::unique_ptr<napalm::Buffer> offsets = offsetBuffer(m_private->ctx, info, scale);
        const color::BlackOffsets & pattern = info.black_offsets;
        const color::Rect2i & area = info.active_area;
        const napalm::ImgRegion block(16, 16);
        const napalm::ImgRegion blocks = napalm::ImgRegion(area.w, area.h).getBlocks(block);
        const int32_t first = int32_t(first_byte / sizeof(uint16_t));
        if (lut)
            m_private->linearize("linearize_samples_with_lut")(0, blocks, block, samples, &linearized_out, first, samples_per_row,
                black * scale, scale * 65535, *offsets, pattern.pattern_columns, pattern.pattern_rows, lut, int32_t(info.linearization_table.size()), area.x, area.y, area.w, area.h);
        else
            m_private->linearize("linearize_samples")(0, blocks, block, samples, &linearized_out, first, samples_per_row,
                black * scale, scale * 65535, *offsets, pattern.pattern_columns, pattern.pattern_rows, area.x, area.y, area.w, area.h);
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
                settings.highest,
                settings.output_black);
        };
        if (mosaic_info.pattern == color::MosaicInfo::PATTERN_XTRANS)
        {
            const auto table = xtransTable(mosaic_info);
            const float green = settings.multipliers[1];
            run(m_private->demosaic_xtrans("demosaic_xtrans"), table[0], table[1], table[2],
                settings.noise_scale * green, settings.noise_offset * green * green);
        }
        else
            run(m_private->demosaic("dfpd_demosaic_image_image_avalue_kernel"), int32_t(mosaic_info.pattern),
                settings.curve * settings.multipliers[1]);
    }

    void RGBLinearize::copyColours(const napalm::Img & photo, napalm::Img & output, napalm::ImgRegion first)
    {
        const napalm::ImgRegion block(16, 16);
        m_private->linearize("part_of_colours")(0, output.img_size.getBlocks(block), block, photo, output, first.x, first.y);
    }
}
