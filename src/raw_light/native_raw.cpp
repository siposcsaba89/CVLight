#include "native_raw.h"

#include <algorithm>
#include <cmath>
#include <numeric>

namespace rl
{
namespace
{
const float WARM_TEMPERATURE = 3000.0f;
const float DAYLIGHT_TEMPERATURE = 6500.0f;
const float UNKNOWN_TEMPERATURE = 5000.0f;

/// Canon stores no colour matrix. Fitted with tools/profile_fit from one CC0 Canon EOS 77D photo.
const std::array<float, 9> FALLBACK_MATRIX{{1.46572f, -0.37000f, -0.09572f,
                                            -0.14783f, 1.40873f, -0.26091f,
                                            -0.12627f, -0.22143f, 1.34770f}};

cvl::MosaicInfo::Pattern patternAt(const std::array<uint8_t, 4> & cfa, int x, int y)
{
    const int first = cfa[(y & 1) * 2 + (x & 1)];
    const int right = cfa[(y & 1) * 2 + ((x + 1) & 1)];
    if (first == 0)
        return cvl::MosaicInfo::PATTERN_RGGB;
    if (first == 2)
        return cvl::MosaicInfo::PATTERN_BGGR;
    return right == 0 ? cvl::MosaicInfo::PATTERN_GRBG : cvl::MosaicInfo::PATTERN_GBRG;
}

Eigen::Vector3f neutralFromGain(const std::array<float, 3> & gain)
{
    const Eigen::Vector3f neutral(1.0f / gain[0], 1.0f / gain[1], 1.0f / gain[2]);
    return neutral / neutral.maxCoeff();
}

const rawdecode::WhiteBalancePreset & nearestPreset(const std::vector<rawdecode::WhiteBalancePreset> & presets,
    float temperature)
{
    return *std::min_element(presets.begin(), presets.end(),
        [temperature](const rawdecode::WhiteBalancePreset & a, const rawdecode::WhiteBalancePreset & b) {
            return std::abs(1.0f / a.temperature - 1.0f / temperature) <
                std::abs(1.0f / b.temperature - 1.0f / temperature);
        });
}

Eigen::Matrix3f forwardMatrix(const std::array<float, 9> & camera_to_srgb)
{
    Eigen::Matrix3f srgb_to_pcs;
    srgb_to_pcs << 0.4361f, 0.3851f, 0.1431f,
                   0.2225f, 0.7169f, 0.0606f,
                   0.0139f, 0.0971f, 0.7141f;
    const Eigen::Matrix3f m = srgb_to_pcs *
        Eigen::Map<const Eigen::Matrix<float, 3, 3, Eigen::RowMajor>>(camera_to_srgb.data());
    const Eigen::Vector3f white = cvl::xy2XYZ(cvl::D50_white_xy);
    return white.cwiseQuotient(m.rowwise().sum()).asDiagonal() * m;
}

/// XYZ to camera matrix that maps the white of the given temperature onto the given camera neutral.
Eigen::Matrix3f colorMatrix(const Eigen::Matrix3f & forward, float temperature, const Eigen::Vector3f & neutral)
{
    const Eigen::Matrix3f to_pcs = cvl::BradfordCromaticAdaptationMatrix(
        cvl::xy2XYZ(cvl::CCT2xy(temperature)), cvl::xy2XYZ(cvl::D50_white_xy));
    return neutral.asDiagonal() * forward.inverse() * to_pcs;
}

cvl::CameraProfile makeProfile(const rawdecode::Info & info)
{
    cvl::CameraProfile profile;
    const Eigen::Matrix3f forward = forwardMatrix(info.has_maker_matrix ? info.maker_matrix : FALLBACK_MATRIX);
    std::vector<std::pair<float, Eigen::Vector3f>> whites(2,
        std::make_pair(UNKNOWN_TEMPERATURE, neutralFromGain(info.wb_gain)));
    if (info.wb_presets.size() >= 2)
    {
        const auto & warm = nearestPreset(info.wb_presets, WARM_TEMPERATURE);
        const auto & daylight = nearestPreset(info.wb_presets, DAYLIGHT_TEMPERATURE);
        if (warm.temperature < daylight.temperature)
        {
            whites[0] = std::make_pair(warm.temperature, neutralFromGain(warm.gain));
            whites[1] = std::make_pair(daylight.temperature, neutralFromGain(daylight.gain));
        }
    }
    for (const auto & white : whites)
    {
        profile.calibration_temperatures.push_back(white.first);
        profile.T_ColorMatrices.push_back(colorMatrix(forward, white.first, white.second));
        profile.T_ForwardMatrices.push_back(forward);
        profile.T_CameraCalibrations.push_back(Eigen::Matrix3f::Identity());
    }
    profile.T_AB = Eigen::Matrix3f::Identity();
    profile.total_baseline_exposure = 0.0f;
    return profile;
}
}

RawFileLoaderStatus toLoaderStatus(rawdecode::Status status)
{
    switch (status)
    {
    case rawdecode::Status::Ok: return STATUS_OK;
    case rawdecode::Status::OpenFailed: return STATUS_FAILED_TO_OPEN;
    default: return STATUS_BAD_FORMAT;
    }
}

const rawdecode::Preview * selectPreview(const rawdecode::Info & info, int preferred_width)
{
    const rawdecode::Preview * best = nullptr;
    const rawdecode::Preview * largest = nullptr;
    for (const rawdecode::Preview & p : info.previews)
    {
        if (p.width > preferred_width && (!best || p.width < best->width))
            best = &p;
        if (!largest || p.width > largest->width)
            largest = &p;
    }
    return best ? best : largest;
}

cv::Mat decodeJpegRgb(const std::vector<uint8_t> & jpeg)
{
    cv::Mat image;
    try
    {
        image = cv::imdecode(jpeg, cv::IMREAD_COLOR | cv::IMREAD_IGNORE_ORIENTATION);
        if (!image.empty())
            cv::cvtColor(image, image, cv::COLOR_BGR2RGB);
    }
    catch (const cv::Exception &)
    {
        image = cv::Mat();
    }
    return image;
}

void fillRawImage(const rawdecode::Info & info, RawImage & image)
{
    image.mosaic_info.data_format = napalm::DATA_TYPE_UNORM_INT16;
    image.mosaic_info.pattern = patternAt(info.cfa, info.crop.x, info.crop.y);
    image.bounds = cvl::Rect2i(0, 0, info.width, info.height);
    image.linearization_info.active_area =
        cvl::Rect2i(info.crop.x, info.crop.y, info.crop.width, info.crop.height);
    image.linearization_info.black_level =
        std::accumulate(info.black.begin(), info.black.end(), 0.0f) / info.black.size();
    image.linearization_info.white_level = info.white;
    image.exif_info.camera_name = info.model;
    image.stage3_gain = 1.0f;
    image.shadow_scale = 1.0f;
    image.setCameraNeutral(neutralFromGain(info.wb_gain));
    image.camera_profiles.push_back(makeProfile(info));
}
}
