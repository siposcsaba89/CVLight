#pragma once
#include <napalm/napalm.h>
#include <Eigen/dense>
#include <vector>
namespace cvl
{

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


    struct MosaicInfo
    {
        enum Pattern : int32_t
        {
            PATTERN_RGGB = 0,
            PATTERN_BGGR = 3,
            PATTERN_GBRG = 2,
            PATTERN_GRBG = 1,
            PATTERN_NON_SET = 256
        };

        enum DataFormat : int32_t
        {
            DATA_FORMAT_UINT16 = 0,
            DATA_FORMAT_UINT8 = 1,
            DATA_FORMAT_NOT_SET = 256
        };

        Pattern pattern = PATTERN_NON_SET;
        DataFormat data_format = DATA_FORMAT_NOT_SET;
        
        std::vector<uint8_t> color_table; //0 red 1 green 2 blue
        int32_t pattern_size_x = 0;
        int32_t pattern_size_y = 0;

    };

    struct LinearizationInfo
    {
        float black_level = 0.0f;
        float white_level = 0.0f;
        float black_delta_h = 0.0f;
        float black_delta_v = 0.0f;
        Rect2i active_area;
        std::vector<uint16_t> linearization_table;
    };

    void convolv(napalm::Context * ctx, const napalm::Buffer * input, napalm::Buffer * output,
        int width, int height, int channel_count,
        const napalm::Buffer * kernel_data, int k_width, int k_height, int stream_idx = 0);
    void convolv(napalm::Context * ctx, const napalm::Img * input, napalm::Img * output,
        const napalm::Buffer * kernel_data, int k_width, int k_height, int stream_idx = 0);

    void demosaic(napalm::Context * ctx, const napalm::Img * input,
        napalm::Img * output,
        const MosaicInfo & mosaic_info);

    void linerize(napalm::Context * ctx, const napalm::Img * input,
        napalm::Img * output,
        const LinearizationInfo & linearize_info,
        napalm::Buffer * d_bayer_pattern_matrix = nullptr, int32_t bpms_x = -1, int32_t bpms_y = -1);
    void linerize(napalm::Context * ctx, const napalm::Img * input,
        napalm::Img * output,
        napalm::Buffer * lut,
        int32_t lut_size,
        const LinearizationInfo & linearize_info);

}