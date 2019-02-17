#pragma once

#include <Eigen/Dense>
#include <memory>
#include <napalm/napalm.h>
#include "CVLight/raw.h"

//#define DATA_COLLECTION_ENABLED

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
            const LinearizationInfo & linearize_info,
            napalm::Buffer * lut, // lut can be nullptr
            napalm::Img * linear_rgb__out,
            const MosaicInfo & mosaic_info,
            DemosaicMethod demosaic_method = DEMOSAIC_METHOD_DFPD,
            napalm::Buffer * d_bayer_pattern_matrix = nullptr,
            int32_t device_queue_id = 0);
        /// linearize raw camera bayer data
        void linearize(
            const napalm::Img * input, /// raw camera data
            napalm::Img * linearized_out, /// linearized output
            const LinearizationInfo & linearize_info,
            napalm::Buffer * lut = nullptr,
            int32_t device_queue_id = 0); // lut can be nullptr
        ///demosaic linearized camera raw data
        void demosaic(
            napalm::Img * linearized_in, /// linearized output
            napalm::Img * linear_rgb__out,
            const MosaicInfo & mosaic_info,
            DemosaicMethod demosaic_method = DEMOSAIC_METHOD_DFPD,
            napalm::Buffer * d_bayer_pattern_matrix = nullptr,
            int32_t device_queue_id = 0);
    private:
        class Private;
        std::unique_ptr<Private> m_private;
        napalm::Context & m_ctx;
#ifdef DATA_COLLECTION_ENABLED
    public:
        std::string m_next_data_name;
#endif
    };
}
