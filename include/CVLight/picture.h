#pragma once

#include <memory>
#include <napalm/napalm.h>

namespace cvl
{
    /// HSVCorrection and ToneMapping in one step, without an image between them. Writes values with 8 bits.
    class Picture
    {
    public:
        struct Input
        {
            const napalm::Img & photo;
            const napalm::Buffer & camera_to_pro_photo;
            const napalm::Buffer & camera_white;
            const napalm::Buffer & output_to_photo;
            const napalm::Buffer & pro_photo_to_output;
            const napalm::Img & curve; /// of the look when there is one, otherwise of the profile
            /// These can be null.
            const napalm::Img * light_base = nullptr;
            const napalm::Buffer * base = nullptr;
            const napalm::Img * hue_sat_map = nullptr;
            const napalm::Img * look_table = nullptr;
            const napalm::Buffer * look_stage = nullptr;
            const napalm::Img * user_curve = nullptr;
            const napalm::Buffer * light = nullptr;
            int32_t first_row = 0; /// of the strip, also in the target, which holds the whole picture
            napalm::ImgRegion size; /// of the strip
            float headroom = 1.0f;
            float exposure = 1.0f; /// a factor
            float black = 0.0f; /// share of the exposed white that is taken away
            bool keeps_hue = false;
        };

        explicit Picture(napalm::Context & ctx);
        ~Picture();
        void operator()(const Input & input, napalm::Img & target);
    private:
        struct Private;
        std::unique_ptr<Private> m_private;
    };
}
