#include "CVLight/rgb_linearize.h"
#include <napalm/gen/programs/demosaic_dfpd.h>
#include <napalm/gen/programs/linearize.h>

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
        const LinearizationInfo & linearize_info,
        napalm::Buffer * lut, 
        napalm::Img * linear_rgb__out, 
        const MosaicInfo & mosaic_info, 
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
        const LinearizationInfo & linearize_info, 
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
        const MosaicInfo & mosaic_info, 
        DemosaicMethod demosaic_method, 
        napalm::Buffer * d_bayer_pattern_matrix,
        int32_t device_queue_id)
    {
        int32_t w = linear_rgb__out->img_size.x;
        int32_t h = linear_rgb__out->img_size.y;
        const int loc_size_x = 16;
        const int loc_size_y = 16;
        m_private->demosaic("dfpd_demosaic_image_image_avalue_kernel")(
            device_queue_id,
            napalm::ImgRegion(w, h).getBlocks(loc_size_x, loc_size_y),
            napalm::ImgRegion(loc_size_x, loc_size_y),
            linearized_in,
            linear_rgb__out,
            int32_t(mosaic_info.pattern),
            w,
            h);
            //d_RGB_cam,
            //d_hue_sat_map_corr,
            //hue_divisions,
            //sat_divisions,
            //val_divisions,
            //white,
            //black,
            //min_black,
            //d_look_table,
            //look_hue_divisions,
            //look_sat_divisions,
            //look_val_divisions,
            //tone_exposure,
            //d_tone_mapping_table,
            //tone_mapping_table_size,
            //d_Final_RGB);
    }

}
