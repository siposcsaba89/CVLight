#pragma once

#include <Eigen/Dense>
#include <memory>
#include <napalm/napalm.h>
namespace cvl
{
    /// The result can be a part of a larger image. An image with 8 bits needs values that are rounded to them.
    struct ToneOutput
    {
        int32_t first_row = 0;
        bool in_8_bits = false;
    };

    class ToneMapping
    {
    public:
        ToneMapping(napalm::Context & ctx);
        ToneMapping(const ToneMapping &) = delete;
        ToneMapping & operator =(const ToneMapping &) = delete;
        ~ToneMapping();
        /// do tone mapping correction; the user curve is applied to the display values and can be null
        /// d_light has the numbers for applyLight() in tone_mapping.cl. Without them the light is not changed, with them the
        /// user curve is needed.
        void operator()(
            const napalm::Img * pro_photo_RGB, /// pro photo hsv corrected RGB
            napalm::Img * sRGB_out, /// sRGB output
            float tone_exposure,
            const napalm::Img * d_tone_mapping_table,
            const napalm::Img * d_user_curve,
            //final rgb params
            napalm::Buffer * d_Final_RGB,
            bool keeps_hue = false, /// of colours that are too bright for the screen, instead of clipping each channel
            int32_t device_queue_id = 0,
            napalm::Buffer * d_light = nullptr,
            ToneOutput output = {});

        /// render with a CameraLook; the user curve is applied to the display values
        void applyLook(
            const napalm::Img * pro_photo_RGB,
            napalm::Img * sRGB_out,
            float exposure,
            const napalm::Img * d_look_curve,
            napalm::Buffer * d_look_stage,
            const napalm::Img * d_user_curve,
            napalm::Buffer * d_Final_RGB,
            bool keeps_hue = false, /// of colours that are too bright for the screen, instead of clipping each channel
            int32_t device_queue_id = 0,
            napalm::Buffer * d_light = nullptr,
            ToneOutput output = {});

    private:
        class Private;
        std::unique_ptr<Private> m_private;
        napalm::Context & m_ctx;
    };
}
