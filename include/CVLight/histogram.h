#pragma once

#include <Eigen/Dense>
#include <memory>
#include <napalm/napalm.h>
#include "CVLight/raw.h"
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
    private:
        class Private;
        std::unique_ptr<Private> m_private;
        napalm::Context & m_ctx;
    };
}
