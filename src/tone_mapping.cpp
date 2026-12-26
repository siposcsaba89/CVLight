#include "CVLight/tone_mapping.h"
#include <napalm/gen/programs/tone_mapping.h>

namespace cvl
{
    class ToneMapping::Private
    {
    public:
        Private(napalm::Context & ctx):
            tone_mapping(*napalm::ProgramStore::create(&ctx))
        {
        }
        napalm::gen::tone_mapping tone_mapping;
        ~Private() {}
    };

    ToneMapping::ToneMapping(napalm::Context & ctx) :
        m_private(new Private(ctx)),
        m_ctx(ctx)
    {
    }

    ToneMapping::~ToneMapping()
    {
    }

    void ToneMapping::operator()(
        const napalm::Img * pro_photo_RGB, /// pro photo hsv corrected RGB
        napalm::Img * sRGB_out, /// sRGB output
        float tone_exposure,
        const napalm::Img * d_tone_mapping_table,
        const napalm::Img * d_user_curve,
        //final rgb params
        napalm::Buffer * d_Final_RGB,
        bool keeps_hue,
        int32_t device_queue_id,
        napalm::Buffer * d_light,
        ToneOutput output)
    {
        int32_t w = pro_photo_RGB->img_size.x;
        int32_t h = pro_photo_RGB->img_size.y;
        const int loc_size_x = 16;
        const int loc_size_y = 16;

        if (d_light)
        {
            m_private->tone_mapping("light_tone_kernel_sRGB")(
                device_queue_id,
                napalm::ImgRegion(w, h).getBlocks(loc_size_x, loc_size_y),
                napalm::ImgRegion(loc_size_x, loc_size_y),
                pro_photo_RGB,
                sRGB_out,
                tone_exposure,
                d_tone_mapping_table,
                d_user_curve,
                d_Final_RGB,
                int32_t(keeps_hue),
                d_light,
                output.first_row,
                int32_t(output.in_8_bits));
        }
        else if (d_user_curve)
        {
            m_private->tone_mapping("tone_mapping_user_curve_kernel_sRGB")(
                device_queue_id,
                napalm::ImgRegion(w, h).getBlocks(loc_size_x, loc_size_y),
                napalm::ImgRegion(loc_size_x, loc_size_y),
                pro_photo_RGB,
                sRGB_out,
                tone_exposure,
                d_tone_mapping_table,
                d_user_curve,
                d_Final_RGB,
                int32_t(keeps_hue),
                output.first_row,
                int32_t(output.in_8_bits));
        }
        else
        {
            m_private->tone_mapping("tone_mapping_kernel_sRGB")(
                device_queue_id,
                napalm::ImgRegion(w, h).getBlocks(loc_size_x, loc_size_y),
                napalm::ImgRegion(loc_size_x, loc_size_y),
                pro_photo_RGB,
                sRGB_out,
                tone_exposure,
                d_tone_mapping_table,
                d_Final_RGB,
                int32_t(keeps_hue),
                output.first_row,
                int32_t(output.in_8_bits));
        }
    }

    void ToneMapping::applyLook(
        const napalm::Img * pro_photo_RGB,
        napalm::Img * sRGB_out,
        float exposure,
        const napalm::Img * d_look_curve,
        napalm::Buffer * d_look_stage,
        const napalm::Img * d_user_curve,
        napalm::Buffer * d_Final_RGB,
        bool keeps_hue,
        int32_t device_queue_id,
        napalm::Buffer * d_light,
        ToneOutput output)
    {
        const int loc_size = 16;
        if (d_light)
            m_private->tone_mapping("light_look_kernel_sRGB")(
                device_queue_id,
                napalm::ImgRegion(pro_photo_RGB->img_size.x, pro_photo_RGB->img_size.y).getBlocks(loc_size, loc_size),
                napalm::ImgRegion(loc_size, loc_size),
                pro_photo_RGB,
                sRGB_out,
                exposure,
                d_look_curve,
                d_look_stage,
                d_user_curve,
                d_Final_RGB,
                int32_t(keeps_hue),
                d_light,
                output.first_row,
                int32_t(output.in_8_bits));
        else
            m_private->tone_mapping("camera_look_kernel_sRGB")(
                device_queue_id,
                napalm::ImgRegion(pro_photo_RGB->img_size.x, pro_photo_RGB->img_size.y).getBlocks(loc_size, loc_size),
                napalm::ImgRegion(loc_size, loc_size),
                pro_photo_RGB,
                sRGB_out,
                exposure,
                d_look_curve,
                d_look_stage,
                d_user_curve,
                d_Final_RGB,
                int32_t(keeps_hue),
                output.first_row,
                int32_t(output.in_8_bits));
    }
}
