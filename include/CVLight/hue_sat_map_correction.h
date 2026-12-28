#pragma once

#include <Eigen/Dense>
#include <memory>
#include <napalm/napalm.h>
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
            /// cam rgb of white, to which brighter values are clipped, then 1 to keep their hue or 0. The same again for the
            /// finished colour. Then two numbers for readWithoutPurple() and what the photo stores for black
            napalm::Buffer * d_camera_white,
            /// 9 numbers of a matrix from the output to the photo, then two flags and the numbers for the lens, see readPhoto()
            napalm::Buffer * d_T_Sensor_Preview,
            const napalm::Img * d_hue_sat_map_corr,
            float exposure, /// a factor
            float black, /// share of the exposed white that is taken away
            const napalm::Img * d_look_table,
            int32_t device_queue_id = 0,
            int32_t first_row = 0, /// row of the whole output where the output image starts
            float headroom = 1.0f, /// how far above white the output can be
            /// From LightBase, with its numbers, see readBase(). The brightness around each pixel is then the last channel of
            /// the output, otherwise 1.
            const napalm::Img * light_base = nullptr,
            napalm::Buffer * d_base = nullptr);
        /// Averages 2 x 2 pixels after clipping them to white. An odd last row or column is repeated.
        void halfSize(
            const napalm::Img * cam_linear_RGB,
            napalm::Img * smaller, /// half the size, rounded up
            napalm::Buffer * d_camera_white,
            int32_t device_queue_id = 0);
        /// Only this part of the smaller image, and up to 15 more pixels to the right and below.
        void halfSize(
            const napalm::Img * cam_linear_RGB,
            napalm::Img * smaller,
            napalm::Buffer * d_camera_white,
            const napalm::ImgRegion & first,
            const napalm::ImgRegion & size,
            int32_t device_queue_id = 0);


    private:
        class Private;
        std::unique_ptr<Private> m_private;
        napalm::Context & m_ctx;
    };
}
