#pragma once

#include <Eigen/Dense>
#include <memory>
#include <napalm/napalm.h>
namespace cvl
{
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
            const napalm::Img * d_tone_mapping_table,
            const napalm::Img * d_user_curve,
            //final rgb params
            napalm::Buffer * d_Final_RGB,
            bool keeps_hue = false, /// of colours that are too bright for the screen, instead of clipping each channel
            int32_t device_queue_id = 0,
            napalm::Buffer * d_light = nullptr,
            bool is_wide = false); /// colours outside sRGB stay, as numbers below 0 and above 1

        /// render with a CameraLook; the user curve is applied to the display values
        void applyLook(
            const napalm::Img * pro_photo_RGB,
            napalm::Img * sRGB_out,
            const napalm::Img * d_look_curve,
            napalm::Buffer * d_look_stage,
            const napalm::Img * d_user_curve,
            napalm::Buffer * d_Final_RGB,
            bool keeps_hue = false, /// of colours that are too bright for the screen, instead of clipping each channel
            int32_t device_queue_id = 0,
            napalm::Buffer * d_light = nullptr,
            bool is_wide = false);

        /// From a wide result to the colours of a file. d_space: see to_output_space() in tone_wide.cl.
        void toOutputSpace(const napalm::Img * wide, napalm::Img * out, napalm::Buffer * d_space, int32_t device_queue_id = 0);

    private:
        class Private;
        std::unique_ptr<Private> m_private;
        napalm::Context & m_ctx;
    };
}
