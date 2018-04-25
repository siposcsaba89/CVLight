#pragma once

#include <Eigen/Dense>
#include <memory>
#include <napalm/napalm.h>
#include "CVLight/raw.h"
namespace cvl
{
    class HSVCorrection
    {
    public:
        HSVCorrection(napalm::Context & ctx);
        HSVCorrection(const HSVCorrection &) = delete;
        HSVCorrection & operator =(const HSVCorrection &) = delete;
        ~HSVCorrection();
        /// do hsv correction
        void operator()(
            const napalm::Img * cam_linear_RGB, /// raw camera RGB
            napalm::Img * hsv_corrected_linear_RGB, /// hsv corrected linear RGB
            napalm::Buffer * d_RGB_cam, /// cam rgb to adbobe pro RGB matrix
            napalm::Buffer * d_T_Sensor_Preview,
            const napalm::Img * d_hue_sat_map_corr,
            float white,
            float black,
            float min_black,
            const napalm::Img * d_look_table,
            int32_t device_queue_id = 0);


    private:
        class Private;
        std::unique_ptr<Private> m_private;
        napalm::Context & m_ctx;
    };
}
