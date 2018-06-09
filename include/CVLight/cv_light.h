#pragma once
#include <napalm/napalm.h>
#include <Eigen/Dense>
#include <vector>
#include <CVLight/color_temperature.h>
#include <CVLight/utils.h>
#include <CVLight/raw.h>

namespace cvl
{

    void convolv(napalm::Context * ctx, const napalm::Buffer * input, napalm::Buffer * output,
        int width, int height, int channel_count,
        const napalm::Buffer * kernel_data, int k_width, int k_height, int stream_idx = 0);
    void convolv(napalm::Context * ctx, const napalm::Img * input, napalm::Img * output,
        const napalm::Buffer * kernel_data, int k_width, int k_height, int stream_idx = 0);

    enum LUTCurveType
    {
        LUT_CURVE_TYPE_SPLINE = 0,
        LUT_CURVE_TYPE_LINEAR = 1
    };

    struct ColorParameters
    {
        std::vector<Eigen::Vector2f> tone_control_points;
        float color_temperature = 5500.0f;
        float color_tint = 2.7f;
        float exposure = 0.0f;
        float shadows = 5.0f;
        float gain = 0.005f;
        float shadow_scale = 0.0f;
        cvl::LUTCurveType lut_curve_type = LUT_CURVE_TYPE_SPLINE;
    };

    void calculateLookUpTable(
        const std::vector<Eigen::Vector2f> & control_points,
        TableF & lut,
        LUTCurveType lut_type = LUT_CURVE_TYPE_SPLINE,
        int width = 1025,
        int height = 1);

    void demosaic(napalm::Context * ctx,
        const napalm::Img * input,
        napalm::Img * output,
        const MosaicInfo & mosaic_info,
        napalm::Buffer * d_bayer_pattern_matrix,
        napalm::Buffer * d_RGB_cam,
        napalm::Img * d_hue_sat_map_corr,
        int32_t hue_divisions,
        int32_t sat_divisions,
        int32_t val_divisions,
        float white,
        float black,
        float min_black,
        napalm::Img * d_look_table,
        int32_t look_hue_divisions,
        int32_t look_sat_divisions,
        int32_t look_val_divisions,
        //tone mapping params
        float tone_exposure,
        napalm::Img * d_tone_mapping_table,
        int32_t tone_mapping_table_size,
        napalm::Buffer * d_Final_RGB);

    void linerize(napalm::Context * ctx, const napalm::Img * input,
        napalm::Img * output,
        const LinearizationInfo & linearize_info,
        napalm::Buffer * lut);
}
