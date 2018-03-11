#pragma once
#include <napalm/napalm.h>
#include <Eigen/dense>
#include <vector>
namespace cvl
{
    const Eigen::Vector3f XYZD50_white(0.9642f, 1.0000f, 0.8251f);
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


    Eigen::Matrix3f BradfordCromaticAdaptationMatrix(
        const Eigen::Vector3f & C_source_WXYZ,
        const Eigen::Vector3f & C_destination_WXYZ);

    Eigen::Vector3f CCTTransformToCIExy(float color_temperature);
    float CIExyToCCT(const Eigen::Vector3f & xyY); ///color correlation temperature

    void findInterpolationCoefficients(
        const float calibColortemp1,
        const float calibColortemp2,
        const float userColortemp,
        float & alfa,
        float & beta
    );

    Eigen::Vector3f CameraNeutralToCIExyWB(
        const Eigen::Vector3f & camera_neutral,
        const Eigen::Matrix3f & T_AB,
        const Eigen::Matrix3f & T_CC1,
        const Eigen::Matrix3f & T_CC2,
        const Eigen::Matrix3f & T_CM1,
        const Eigen::Matrix3f & T_CM2,
        const float calibColortemp1,
        const float calibColortemp2);

    Eigen::Matrix3f T_XYZ_D50_Cam(
        const Eigen::Matrix3f * T_FM, /// forward matrix
        const Eigen::Matrix3f & T_AB, /// analog balance
        const Eigen::Matrix3f * T_CC, /// camera calibration
        const Eigen::Matrix3f * T_CM, /// color matrix
        float calib_color_temp1, /// forward matrix2
        float calib_color_temp2, /// forward matrix2
        float user_color_temp
    );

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
        const MosaicInfo & mosaic_info,
        napalm::Buffer * d_bayer_pattern_matrix,
        napalm::Buffer * d_sRGB_cam);

    void linerize(napalm::Context * ctx, const napalm::Img * input,
        napalm::Img * output,
        const LinearizationInfo & linearize_info,
        napalm::Buffer * lut);

}