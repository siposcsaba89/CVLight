#include "CVLight/histogram.h"
#include <napalm/gen/programs/kernel_histogram.h>

namespace cvl
{
    class Histogram::Private
    {
    public:
        Private(napalm::Context & ctx):
            histogram_kernel(*napalm::ProgramStore::create(&ctx))
        {
        }
        napalm::gen::kernel_histogram histogram_kernel;
        std::unique_ptr<napalm::Buffer> m_d_temporal_histograms;
        std::unique_ptr<napalm::Buffer> m_d_histogram;
        ~Private() {}
    };

    Histogram::Histogram(napalm::Context & ctx) :
        m_private(new Private(ctx)),
        m_ctx(ctx)
    {
    }

    Histogram::~Histogram()
    {
    }

    void Histogram::operator()(
        const napalm::Img * d_input_img,
        int32_t device_queue_id,
        std::optional<HistogramRows> rows)
    {
        const HistogramRows part = rows.value_or(HistogramRows{0, d_input_img->img_size.y});

        int32_t num_pixel_per_thread = 16;
        // round up so trailing columns are not skipped (kernel guards idx < image_width)
        int32_t w = (d_input_img->img_size.x + num_pixel_per_thread - 1) / num_pixel_per_thread;
        int32_t h = part.count;
        auto block_size = napalm::ImgRegion(16, 16);
        auto block_num = napalm::ImgRegion(w, h).getBlocks(block_size);
        size_t temporal_hist_size = block_num.x * block_num.y * 256 * 3 * sizeof(uint32_t);

        if (!m_private->m_d_temporal_histograms || 
            m_private->m_d_temporal_histograms->buff_size < temporal_hist_size)
        {
            m_private->m_d_temporal_histograms.reset(m_ctx.createBuffer(temporal_hist_size));
        }

        if (!m_private->m_d_histogram ||
            m_private->m_d_histogram->buff_size < 256 * 3 * sizeof(uint32_t))
        {
            m_private->m_d_histogram.reset(m_ctx.createBuffer(256 * 3 * sizeof(uint32_t),
                napalm::MEM_FLAG_READ_WRITE));
        }

        //if (d_look_table && d_hue_sat_map_corr)
        {
            m_private->histogram_kernel("histogram_image_rgba_unorm8")(
                0,
                block_num,
                block_size,
                d_input_img,
                num_pixel_per_thread,
                m_private->m_d_temporal_histograms.get(),
                part.first,
                part.count,
                part.in_picture);
            
            auto block_size_agg = napalm::ImgRegion(256);
            auto block_num_agg = napalm::ImgRegion(256 * 3).getBlocks(block_size_agg);
            m_private->histogram_kernel("histogram_sum_partial_results_unorm8")(
                0,
                block_num_agg,
                block_size_agg,
                m_private->m_d_temporal_histograms.get(),
                block_num.x * block_num.y,
                m_private->m_d_histogram.get());
        }
    }

    void Histogram::countClipped(const napalm::Img * d_input_img, napalm::Buffer * d_count, int32_t device_queue_id,
        std::optional<HistogramRows> rows)
    {
        const HistogramRows part = rows.value_or(HistogramRows{0, d_input_img->img_size.y});
        int32_t num_pixel_per_thread = 16;
        auto block_size = napalm::ImgRegion(16, 16);
        auto block_num = napalm::ImgRegion(d_input_img->img_size.x, part.count)
            .getBlocks(num_pixel_per_thread).getBlocks(block_size);
        m_private->histogram_kernel("count_clipped")(
            device_queue_id,
            block_num,
            block_size,
            d_input_img,
            num_pixel_per_thread,
            d_count,
            part.first,
            part.count,
            part.in_picture);
    }

    napalm::Buffer * Histogram::getHistogram()
    {
        return m_private->m_d_histogram.get();
    }
}
