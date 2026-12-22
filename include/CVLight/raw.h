#pragma once

#include <Eigen/Dense>
#include "CVLight/utils.h"
#include "CVLight/color_temperature.h"
#include <array>
#include <memory>
#include <string>
#include <napalm/napalm.h>

namespace cvl
{
float illuminantToTemperature(uint32_t illuminant);
const float * getDefaultToneTableData();
size_t getDefaultToneTableSize();


enum LUTCurveType
{
    LUT_CURVE_TYPE_SPLINE = 0,
    LUT_CURVE_TYPE_LINEAR = 1
};

struct ColorParameters
{
    std::vector<Eigen::Vector2f> tone_control_points;
    ColorTemperature color_temprature = Eigen::Vector2f(0.33242f, 0.34743f);
    float exposure = 0.0f;
    float shadows = 5.0f;
    float gain = 0.005f;
    float shadow_scale = 0.0f;

    float calculateExposure(float total_baseline_exposure) const
    {
        return exposure + total_baseline_exposure -
            (std::log(gain) / std::log(2.0f));
    }

    // Matches dng_render_task::Start (dng_render.cpp): positive exposure is applied only
    // through the white point of the exposure ramp; negative exposure is applied only
    // through the exposure tone curve (exposureTone in tone_mapping.cl).
    float calculateWhite(float total_baseline_exposure) const
    {
        return 1.0f /
            std::pow(2.0f, std::max(0.0f, calculateExposure(total_baseline_exposure)));
    }

    float calculateBlack(float total_baseline_exposure) const
    {
        return std::min(
            shadows * shadow_scale * gain * 0.001f,
            0.99f * calculateWhite(total_baseline_exposure));
    }

    cvl::LUTCurveType lut_curve_type = LUT_CURVE_TYPE_SPLINE;
};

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

    Pattern pattern = PATTERN_NON_SET;
    napalm::DataType data_format = napalm::DATA_TYPE_UNSIGNED_INT8;

    TableU8 color_table; //0 red 1 green 2 blue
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

enum LightSource
{
    LIGHT_SOURCE_Unknown = 0,
    LIGHT_SOURCE_Daylight = 1,
    LIGHT_SOURCE_Fluorescent = 2,
    LIGHT_SOURCE_Tungsten = 3,
    LIGHT_SOURCE_Flash = 4,
    LIGHT_SOURCE_FineWeather = 9,
    LIGHT_SOURCE_CloudyWeather = 10,
    LIGHT_SOURCE_Shade = 11,
    LIGHT_SOURCE_DaylightFluorescent = 12,		// D  5700 - 7100K
    LIGHT_SOURCE_DayWhiteFluorescent = 13,		// N  4600 - 5500K
    LIGHT_SOURCE_CoolWhiteFluorescent = 14,		// W  3800 - 4500K
    LIGHT_SOURCE_WhiteFluorescent = 15,		// WW 3250 - 3800K
    LIGHT_SOURCE_WarmWhiteFluorescent = 16,		// L  2600 - 3250K
    LIGHT_SOURCE_StandardLightA = 17,
    LIGHT_SOURCE_StandardLightB = 18,
    LIGHT_SOURCE_StandardLightC = 19,
    LIGHT_SOURCE_D55 = 20,
    LIGHT_SOURCE_D65 = 21,
    LIGHT_SOURCE_D75 = 22,
    LIGHT_SOURCE_D50 = 23,
    LIGHT_SOURCE_ISOStudioTungsten = 24,

    lsOther = 255

};

struct ExifInfo
{
    std::string camera_name;
    std::string lens_name;
};

struct HueSatMap
{
#pragma pack(push, 4)
    struct HSBModify
    {
        float hue_shift = 0.0f;
        float sat_scale = 0.0f;
        float val_scale = 0.0f;
        float tmp_val;
    };
#pragma pack(pop)
    uint32_t hue_divisions;
    uint32_t sat_divisions;
    uint32_t val_divisions;

    uint32_t hue_step;
    uint32_t val_step;

    std::vector<HSBModify> deltas;
    //~HueSatMap() {}

};

/// Rendering fitted to the camera's own JPEGs, replaces the default tone curve.
struct CameraLook
{
    static const int SATURATION_KNOTS = 6;

    std::vector<float> curve; /// linear sRGB to display value, sampled at (i / (size - 1))^2

    /// luma weights, chroma matrix (Cb, Cr; row major), saturation knots (luma), saturation gains
    std::array<float, 3 + 4 + 2 * SATURATION_KNOTS> stage{{0.299f, 0.587f, 0.114f,
                                                           1.0f, 0.0f, 0.0f, 1.0f,
                                                           0.0f, 0.2f, 0.4f, 0.6f, 0.8f, 1.0f,
                                                           1.0f, 1.0f, 1.0f, 1.0f, 1.0f, 1.0f}};
};

struct CameraProfile
{
    //~CameraProfile() {};
    CameraProfile();
    std::vector<Eigen::Matrix3f> T_ColorMatrices; /// color matrices
    std::vector<Eigen::Matrix3f> T_CameraCalibrations; /// calibration matrices
    //std::vector<Eigen::Matrix3f> T_ReductionMatrices; /// reduction matrices
    std::vector<Eigen::Matrix3f> T_ForwardMatrices; /// forward matrices
    Eigen::Matrix3f T_AB; /// diag(Analog Balance)
    std::vector<float> calibration_temperatures;
    std::vector<HueSatMap> hue_sat_map;
    std::shared_ptr<HueSatMap> look_table;
    std::shared_ptr<const CameraLook> look;
    std::string name = "DNG profile";
    float total_baseline_exposure;

    int32_t id = -1;

    static int32_t id_counter;
};

struct UserCameraProfile
{
    void updateCameraProfile(const CameraProfile & cam_profile,
                             napalm::Context & ctx,
                             const Eigen::Vector2f & xy_white);

    void updateCameraProfile(const CameraProfile & cam_profile,
                             napalm::Context & ctx,
                             const Eigen::Vector3f & cam_neutral);

    void updateCameraProfile(const CameraProfile & cam_profile,
                             napalm::Context & ctx);

    const CameraProfile * camera_profile = nullptr;

    float black() const;
    float white() const;
    float exposure() const;

    ///calculated values
    Eigen::Matrix3f T_CM_I; /// interpolated color matrix
    Eigen::Matrix3f T_CC_I; /// interpolated camera calib matrix
    Eigen::Matrix3f T_RM_I; /// interpolated reduction matrix
    Eigen::Matrix3f T_FM_I; /// interpolated forward matrix
    HueSatMap hue_sat_map_I;

    Eigen::Vector3f camera_white;
    Eigen::Matrix3f T_Cam_PCS;
    Eigen::Matrix3f T_PCS_Cam;

    Eigen::Matrix3f T_RGB_Cam;
    Eigen::Matrix3f T_Final_RGB;

    //float calc_exposure;
    //float white;
    //float black;

    ColorParameters color_params;

    int32_t user_prof_id = -1;
};

}
