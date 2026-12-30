#include "CVLight/tone_mapping.h"
#include <napalm/gen/programs/tone_mapping.h>
#include <napalm/gen/programs/tone_wide.h>

namespace cvl
{
    class ToneMapping::Private
    {
    public:
        Private(napalm::Context & ctx):
            tone_mapping(*napalm::ProgramStore::create(&ctx)),
            tone_wide(*napalm::ProgramStore::create(&ctx))
        {
        }
        napalm::gen::tone_mapping tone_mapping;
        napalm::gen::tone_wide tone_wide;
        napalm::Kernel & kernel(bool is_wide, const std::string & name)
        {
            return is_wide ? tone_wide(name) : tone_mapping(name);
        }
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
        const napalm::Img * d_tone_mapping_table,
        const napalm::Img * d_user_curve,
        //final rgb params
        napalm::Buffer * d_Final_RGB,
        bool keeps_hue,
        int32_t device_queue_id,
        napalm::Buffer * d_light,
        bool is_wide)
    {
        int32_t w = sRGB_out->img_size.x;
        int32_t h = sRGB_out->img_size.y;
        const int loc_size_x = 16;
        const int loc_size_y = 16;

        if (d_light)
        {
            m_private->kernel(is_wide, "light_tone_kernel_sRGB")(
                device_queue_id,
                napalm::ImgRegion(w, h).getBlocks(loc_size_x, loc_size_y),
                napalm::ImgRegion(loc_size_x, loc_size_y),
                pro_photo_RGB,
                sRGB_out,
                d_tone_mapping_table,
                d_user_curve,
                d_Final_RGB,
                int32_t(keeps_hue),
                d_light);
        }
        else if (d_user_curve)
        {
            m_private->kernel(is_wide, "tone_mapping_user_curve_kernel_sRGB")(
                device_queue_id,
                napalm::ImgRegion(w, h).getBlocks(loc_size_x, loc_size_y),
                napalm::ImgRegion(loc_size_x, loc_size_y),
                pro_photo_RGB,
                sRGB_out,
                d_tone_mapping_table,
                d_user_curve,
                d_Final_RGB,
                int32_t(keeps_hue));
        }
        else
        {
            m_private->kernel(is_wide, "tone_mapping_kernel_sRGB")(
                device_queue_id,
                napalm::ImgRegion(w, h).getBlocks(loc_size_x, loc_size_y),
                napalm::ImgRegion(loc_size_x, loc_size_y),
                pro_photo_RGB,
                sRGB_out,
                d_tone_mapping_table,
                d_Final_RGB,
                int32_t(keeps_hue));
        }
    }

    void ToneMapping::applyLook(
        const napalm::Img * pro_photo_RGB,
        napalm::Img * sRGB_out,
        const napalm::Img * d_look_curve,
        napalm::Buffer * d_look_stage,
        const napalm::Img * d_user_curve,
        napalm::Buffer * d_Final_RGB,
        bool keeps_hue,
        int32_t device_queue_id,
        napalm::Buffer * d_light,
        bool is_wide)
    {
        const int loc_size = 16;
        if (d_light)
            m_private->kernel(is_wide, "light_look_kernel_sRGB")(
                device_queue_id,
                napalm::ImgRegion(sRGB_out->img_size.x, sRGB_out->img_size.y).getBlocks(loc_size, loc_size),
                napalm::ImgRegion(loc_size, loc_size),
                pro_photo_RGB,
                sRGB_out,
                d_look_curve,
                d_look_stage,
                d_user_curve,
                d_Final_RGB,
                int32_t(keeps_hue),
                d_light);
        else
            m_private->kernel(is_wide, "camera_look_kernel_sRGB")(
                device_queue_id,
                napalm::ImgRegion(sRGB_out->img_size.x, sRGB_out->img_size.y).getBlocks(loc_size, loc_size),
                napalm::ImgRegion(loc_size, loc_size),
                pro_photo_RGB,
                sRGB_out,
                d_look_curve,
                d_look_stage,
                d_user_curve,
                d_Final_RGB,
                int32_t(keeps_hue));
    }

    void ToneMapping::toOutputSpace(const napalm::Img * wide, napalm::Img * out, napalm::Buffer * d_space, int32_t device_queue_id)
    {
        const int loc_size = 16;
        m_private->tone_wide("to_output_space")(
            device_queue_id,
            napalm::ImgRegion(out->img_size.x, out->img_size.y).getBlocks(loc_size, loc_size),
            napalm::ImgRegion(loc_size, loc_size),
            wide,
            out,
            d_space);
    }
}
