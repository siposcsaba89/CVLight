#pragma once

#include <Eigen/Dense>
#include <memory>
#include <napalm/napalm.h>
namespace cvl
{
    class Histogram
    {
    public:
        Histogram(napalm::Context & ctx);
        Histogram(const Histogram &) = delete;
        Histogram & operator =(const Histogram &) = delete;
        ~Histogram();
        // calculate histogram
        void operator()(
            const napalm::Img * input_img, // input rgb image
            int32_t device_queue_id = 0);
        napalm::Buffer * getHistogram();
        /// Adds the number of pixels with a channel at 1.0 to a buffer that holds one uint32_t.
        void countClipped(
            const napalm::Img * input_img,
            napalm::Buffer * d_count,
            int32_t device_queue_id = 0);
    private:
        class Private;
        std::unique_ptr<Private> m_private;
        napalm::Context & m_ctx;
    };
}
