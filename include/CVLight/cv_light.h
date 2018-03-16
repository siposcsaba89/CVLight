#pragma once
#include <napalm/napalm.h>
#include <Eigen/dense>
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

    void demosaic(napalm::Context * ctx, const napalm::Img * input,
        napalm::Img * output,
        const MosaicInfo & mosaic_info,
        napalm::Buffer * d_bayer_pattern_matrix,
        //rgb matrix
        napalm::Buffer * d_RGB_cam,
        //sat correction params
        napalm::Img * d_hue_sat_map_corr,
        int32_t hue_divisions,
        int32_t sat_divisions,
        int32_t val_divisions,
        //exposure params
        float white,
        float black,
        float min_black,
        //look table params
        napalm::Img * d_look_table,
        int32_t look_hue_divisions,
        int32_t look_sat_divisions,
        int32_t look_val_divisions,
        //tone mapping params
        float tone_exposure,
        napalm::Img * d_tone_mapping_table,
        int32_t tone_mapping_table_size,
        //final rgb params
        napalm::Buffer * d_Final_RGB);

    void linerize(napalm::Context * ctx, const napalm::Img * input,
        napalm::Img * output,
        const LinearizationInfo & linearize_info,
        napalm::Buffer * lut);
}
