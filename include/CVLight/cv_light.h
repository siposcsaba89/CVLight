#pragma once
#include <napalm/napalm.h>
#include <Eigen/dense>

namespace cvl
{

    struct MosaicInfo
    {
        enum Pattern : int32_t
        {
            PATTERN_RGGB = 0,
            PATTERN_BGGR = 1,
            PATTERN_GBRG = 2,
            PATTERN_GRBG = 3
        };

        enum DataFormat : int32_t
        {
            DATA_FORMAT_UINT16 = 0,
            DATA_FORMAT_UINT8 = 1
        };

        Pattern pattern;
        DataFormat data_format;
    };

    void convolv(napalm::Context * ctx, const napalm::Buffer * input, napalm::Buffer * output,
        int width, int height, int channel_count,
        const napalm::Buffer * kernel_data, int k_width, int k_height, int stream_idx = 0);
    void convolv(napalm::Context * ctx, const napalm::Img * input, napalm::Img * output,
        const napalm::Buffer * kernel_data, int k_width, int k_height, int stream_idx = 0);

    void demosaic(napalm::Context * ctx, const napalm::Img * input,
        napalm::Img * output,
        const MosaicInfo & mosaic_info);

    template<typename T>
    struct Rect2
    {
        T x = T(0);
        T y = T(0);
        T w = T(0);
        T h = T(0);

        T area() { return w * h; }

        Rect2(T xx = T(0), T yy = T(0), T ww = T(0), T hh = T(0)) :
            x(xx), y(yy), w(ww), h(hh) {}
    };

    typedef Rect2<float> Rect2f;
    typedef Rect2<int32_t> Rect2i;

}