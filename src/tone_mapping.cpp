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
        napalm::Img * d_tone_mapping_table,
        //int32_t tone_mapping_table_size,
        //final rgb params
        napalm::Buffer * d_Final_RGB,
        int32_t device_queue_id)
    {
        int32_t w = sRGB_out->img_size.x;
        int32_t h = sRGB_out->img_size.y;
        const int loc_size_x = 16;
        const int loc_size_y = 16;

        //if (d_look_table && d_hue_sat_map_corr)
        {
            m_private->tone_mapping("tone_mapping_kernel_sRGB")(
                device_queue_id,
                napalm::ImgRegion(w, h).getBlocks(loc_size_x, loc_size_y),
                napalm::ImgRegion(loc_size_x, loc_size_y),
                pro_photo_RGB,
                sRGB_out,
                tone_exposure,
                d_tone_mapping_table,
                d_Final_RGB);
        }
    }
}
