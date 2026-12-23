#include "CVLight/rgb_linearize.h"
#include <napalm/gen/programs/demosaic_dfpd.h>
#include <napalm/gen/programs/linearize.h>
#ifdef DATA_COLLECTION_ENABLED
#include <opencv2/opencv.hpp>
#endif
namespace cvl
{
    class RGBLinearize::Private
    {
    public:
        Private(napalm::Context & ctx):
            demosaic(*napalm::ProgramStore::create(&ctx)),
            linearize(*napalm::ProgramStore::create(&ctx))
        {
        }
        napalm::gen::demosaic_dfpd demosaic;
        napalm::gen::linearize linearize;
#ifdef DATA_COLLECTION_ENABLED
        std::unique_ptr<napalm::Img> linear_rgb__out_sub;
        std::unique_ptr<napalm::Img> bayer__out_sub;
#endif
    };

    RGBLinearize::RGBLinearize(napalm::Context & ctx) :
        m_private(new Private(ctx)),
        m_ctx(ctx)
    {
    }

    RGBLinearize::~RGBLinearize()
    {
    }

    void RGBLinearize::operator()(
        const napalm::Img * input, 
        napalm::Img * linearized_out,
        const color::LinearizationInfo & linearize_info,
        napalm::Buffer * lut, 
        napalm::Img * linear_rgb__out, 
        const color::MosaicInfo & mosaic_info, 
        DemosaicMethod demosaic_method, 
        napalm::Buffer * d_bayer_pattern_matrix,
        int32_t device_queue_id)
    {
        linearize(input,
            linearized_out, 
            linearize_info, lut,
            device_queue_id);
        demosaic(linearized_out, linear_rgb__out,
            mosaic_info, 
            demosaic_method, 
            d_bayer_pattern_matrix,
            device_queue_id);
    }

    void RGBLinearize::linearize(
        const napalm::Img * input, 
        napalm::Img * linearized_out, 
        const color::LinearizationInfo & linearize_info, 
        napalm::Buffer * lut, 
        int32_t device_queue_id)
    {
        float black_level = linearize_info.black_delta_h + 
            linearize_info.black_delta_v +
            linearize_info.black_level;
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

    void RGBLinearize::demosaic(
        napalm::Img * linearized_in, 
        napalm::Img * linear_rgb__out, 
        const color::MosaicInfo & mosaic_info, 
        DemosaicMethod demosaic_method, 
        napalm::Buffer * d_bayer_pattern_matrix,
        int32_t device_queue_id)
    {
        int32_t w = linear_rgb__out->img_size.x;
        int32_t h = linear_rgb__out->img_size.y;
        constexpr int loc_size_x = 16;
        constexpr int loc_size_y = 16;
#ifndef DATA_COLLECTION_ENABLED


        m_private->demosaic("dfpd_demosaic_image_image_avalue_kernel")(
            device_queue_id,
            napalm::ImgRegion(w, h).getBlocks(loc_size_x, loc_size_y),
            napalm::ImgRegion(loc_size_x, loc_size_y),
            linearized_in,
            linear_rgb__out,
            int32_t(mosaic_info.pattern),
            w,
            h);
#endif // !DATA_COLLECTION_ENABLED
#ifdef DATA_COLLECTION_ENABLED
        //cv::Mat demosaiced(h, w, CV_16UC4);
        //linear_rgb__out->read(demosaiced.data);
        //cv::Mat tmp;
        //demosaiced.convertTo(tmp, CV_8UC4, 256.0 / 65535);
        //cv::cvtColor(tmp, tmp, cv::COLOR_RGB2BGR);
        //cv::imwrite(m_next_data_name + "demosaiced.png", tmp);
        // (re)allocate when missing or when the input size changed
        if (!m_private->linear_rgb__out_sub || !m_private->bayer__out_sub ||
            m_private->linear_rgb__out_sub->img_size.x != w / 2 ||
            m_private->linear_rgb__out_sub->img_size.y != h / 2 ||
            m_private->bayer__out_sub->img_size.x != w / 2 ||
            m_private->bayer__out_sub->img_size.y != h / 2)
        {
            napalm::ImgFormat format(napalm::IMG_CHANNEL_FORMAT_RGBA,
                napalm::DATA_TYPE_UNORM_INT16);
            m_private->linear_rgb__out_sub.reset(
                m_ctx.createImg(format, napalm::ImgRegion(w/2, h/ 2)));
            napalm::ImgFormat format_bayer(napalm::IMG_CHANNEL_FORMAT_INTENSITY,
                napalm::DATA_TYPE_UNORM_INT16);
            m_private->bayer__out_sub.reset(
                m_ctx.createImg(format_bayer, napalm::ImgRegion(w / 2, h / 2)));
        }
        {
            int32_t w = m_private->linear_rgb__out_sub->img_size.x;
            int32_t h = m_private->linear_rgb__out_sub->img_size.y;

            m_private->demosaic("sub_sampling_demosaic_image")(
                device_queue_id,
                napalm::ImgRegion(w, h).getBlocks(loc_size_x, loc_size_y),
                napalm::ImgRegion(loc_size_x, loc_size_y),
                linearized_in,
                m_private->linear_rgb__out_sub.get(),
                m_private->bayer__out_sub.get(),
                int32_t(mosaic_info.pattern),
                w,
                h);
            cv::Mat bayer(h, w, CV_16UC1);
            m_private->bayer__out_sub->read(bayer.data, napalm::SYNC_MODE_BLOCKING);
            cv::Mat rgb_out(h, w, CV_16UC4);
            m_private->linear_rgb__out_sub->read(rgb_out.data, napalm::SYNC_MODE_ASYNC);
            cv::imwrite(m_next_data_name + "_bayer.png", bayer);
            m_ctx.finish(0);
            cv::cvtColor(rgb_out, rgb_out, cv::COLOR_RGBA2BGR);
            cv::imwrite(m_next_data_name + "_rgb.png", rgb_out);
        }

#endif
    }

}
