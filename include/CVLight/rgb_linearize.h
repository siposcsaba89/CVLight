#pragma once

#include <Eigen/Dense>
#include <memory>
#include <string>
#include <napalm/napalm.h>
#include <color/sensor.h>

// DATA_COLLECTION_ENABLED is set by CMake (option CVLIGHT_DATA_COLLECTION), never here

namespace cvl
{
    enum DemosaicMethod : int32_t
    {
        DEMOSAIC_METHOD_DFPD = 0,
    };

    class RGBLinearize
    {
    public:
        RGBLinearize(napalm::Context & ctx);
        RGBLinearize(const RGBLinearize &) = delete;
        RGBLinearize & operator =(const RGBLinearize &) = delete;
        ~RGBLinearize();
        /// do linearization and demosaic conversion
        void operator()(
            const napalm::Img * input, /// raw camera data
            napalm::Img * linearized_out, /// linearized output
            const color::LinearizationInfo & linearize_info,
            napalm::Buffer * lut, // lut can be nullptr
            napalm::Img * linear_rgb__out,
            const color::MosaicInfo & mosaic_info,
            DemosaicMethod demosaic_method = DEMOSAIC_METHOD_DFPD,
            napalm::Buffer * d_bayer_pattern_matrix = nullptr,
            int32_t device_queue_id = 0);
        /// linearize raw camera bayer data
        void linearize(
            const napalm::Img * input, /// raw camera data
            napalm::Img * linearized_out, /// linearized output
            const color::LinearizationInfo & linearize_info,
            napalm::Buffer * lut = nullptr,
            int32_t device_queue_id = 0); // lut can be nullptr
        ///demosaic linearized camera raw data
        void demosaic(
            napalm::Img * linearized_in, /// linearized output
            napalm::Img * linear_rgb__out,
            const color::MosaicInfo & mosaic_info,
            DemosaicMethod demosaic_method = DEMOSAIC_METHOD_DFPD,
            napalm::Buffer * d_bayer_pattern_matrix = nullptr,
            int32_t device_queue_id = 0);
    private:
        class Private;
        std::unique_ptr<Private> m_private;
        napalm::Context & m_ctx;
    public:
        /// Output name prefix used by the DATA_COLLECTION_ENABLED build of rgb_linearize.cpp.
        /// Always declared so the class layout does not depend on the macro
        /// (otherwise TUs compiled with different defines would disagree: ODR violation).
        std::string m_next_data_name;
    };
}
