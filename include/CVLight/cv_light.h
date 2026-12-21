#pragma once
#include <napalm/napalm.h>
#include <Eigen/Dense>
#include <vector>
#include <CVLight/color_temperature.h>
#include <CVLight/utils.h>
#include <CVLight/raw.h>

namespace cvl
{

class HostImage
{
public:
private:
};


void convolv(napalm::Context * ctx, const napalm::Buffer * input, napalm::Buffer * output,
             int width, int height, int channel_count,
             const napalm::Buffer * kernel_data, int k_width, int k_height, int stream_idx = 0);
void convolv(napalm::Context * ctx, const napalm::Img * input, napalm::Img * output,
             const napalm::Buffer * kernel_data, int k_width, int k_height, int stream_idx = 0);

void calculateLookUpTable(
    const std::vector<Eigen::Vector2f> & control_points,
    TableF & lut,
    LUTCurveType lut_type = LUT_CURVE_TYPE_SPLINE,
    int width = 1025,
    int height = 1);

void linerize(napalm::Context * ctx, const napalm::Img * input,
              napalm::Img * output,
              const LinearizationInfo & linearize_info,
              napalm::Buffer * lut);
}
