#include "CVLight/camera_look.h"

#include <algorithm>
#include <cmath>
#include <iostream>
#include <stdexcept>
#include <boost/filesystem.hpp>
#include <opencv2/core.hpp>
#include "CVLight/cv_light.h"

namespace cvl
{
namespace
{
const int CURVE_SAMPLES = 1024;
const uint32_t MAX_DIVISIONS = 1024;

void appendNumbers(const cv::FileNode & node, std::vector<float> & values)
{
    if (node.isSeq())
    {
        for (const cv::FileNode & child : node)
            appendNumbers(child, values);
        return;
    }
    if (!node.isInt() && !node.isReal())
        throw std::runtime_error("number expected");
    const float value = static_cast<float>(node.real());
    if (!std::isfinite(value))
        throw std::runtime_error("number out of range");
    values.push_back(value);
}

std::vector<float> numbers(const cv::FileNode & node, size_t count = 0)
{
    std::vector<float> values;
    appendNumbers(node, values);
    if (values.empty() || (count != 0 && values.size() != count))
        throw std::runtime_error("wrong number of values");
    return values;
}

float interpolate(const std::vector<float> & x, const std::vector<float> & y, float v)
{
    const size_t i = std::upper_bound(x.begin(), x.end(), v) - x.begin();
    if (i == 0)
        return y.front();
    if (i == x.size())
        return y.back();
    return y[i - 1] + (y[i] - y[i - 1]) * (v - x[i - 1]) / (x[i] - x[i - 1]);
}

void requireIncreasing(const std::vector<float> & x)
{
    if (std::adjacent_find(x.begin(), x.end(), std::greater_equal<float>()) != x.end())
        throw std::runtime_error("knots must increase");
}

HueSatMap readHueSatMap(const cv::FileNode & node)
{
    const std::vector<float> dims = numbers(node["dims"], 3);
    for (float d : dims)
        if (d < 1.0f || d > MAX_DIVISIONS)
            throw std::runtime_error("bad hue/sat map size");
    HueSatMap map;
    map.hue_divisions = static_cast<uint32_t>(dims[0]);
    map.sat_divisions = static_cast<uint32_t>(dims[1]);
    map.val_divisions = static_cast<uint32_t>(dims[2]);
    map.hue_step = map.sat_divisions;
    map.val_step = map.hue_step * map.hue_divisions;
    const size_t count = static_cast<size_t>(map.val_step) * map.val_divisions;
    const std::vector<float> data = numbers(node["data"], count * 3);
    map.deltas.resize(count);
    for (size_t i = 0; i < count; ++i)
    {
        map.deltas[i].hue_shift = data[i * 3];
        map.deltas[i].sat_scale = data[i * 3 + 1];
        map.deltas[i].val_scale = data[i * 3 + 2];
        map.deltas[i].tmp_val = 0.0f;
    }
    return map;
}

std::shared_ptr<CameraLook> readLook(const cv::FileNode & root)
{
    const std::vector<float> x = numbers(root["tone_curve"]["x"]);
    const std::vector<float> y = numbers(root["tone_curve"]["y"], x.size());
    requireIncreasing(x);
    auto look = std::make_shared<CameraLook>();
    look->curve.resize(CURVE_SAMPLES);
    for (int i = 0; i < CURVE_SAMPLES; ++i)
    {
        const float root_x = i / (CURVE_SAMPLES - 1.0f);
        look->curve[i] = interpolate(x, y, root_x * root_x);
    }

    const cv::FileNode stage = root["colour_stage"];
    if (!stage.empty())
    {
        const std::vector<float> luma = numbers(stage["luma_weights"], 3);
        const std::vector<float> chroma = numbers(stage["chroma_matrix_cb_cr"], 4);
        const std::vector<float> knots = numbers(stage["saturation"]["luma"], CameraLook::SATURATION_KNOTS);
        const std::vector<float> gains = numbers(stage["saturation"]["gain"], CameraLook::SATURATION_KNOTS);
        requireIncreasing(knots);
        if (luma[1] <= 0.0f)
            throw std::runtime_error("bad luma weights");
        if (*std::min_element(gains.begin(), gains.end()) <= 0.0f)
            throw std::runtime_error("saturation must be positive");
        auto out = look->stage.begin();
        for (const std::vector<float> * part : {&luma, &chroma, &knots, &gains})
            out = std::copy(part->begin(), part->end(), out);
    }
    return look;
}

bool listsCamera(const cv::FileNode & cameras, const std::string & camera_name)
{
    for (const cv::FileNode & camera : cameras)
        if (camera.isString() && camera.string() == camera_name)
            return true;
    return false;
}
}

Eigen::Matrix3f forwardMatrixFromSrgb(const Eigen::Matrix3f & camera_to_srgb)
{
    Eigen::Matrix3f srgb_to_pcs;
    srgb_to_pcs << 0.4361f, 0.3851f, 0.1431f,
                   0.2225f, 0.7169f, 0.0606f,
                   0.0139f, 0.0971f, 0.7141f;
    const Eigen::Matrix3f m = srgb_to_pcs * camera_to_srgb;
    const Eigen::Vector3f white = xy2XYZ(D50_white_xy);
    const Eigen::Vector3f sums = m.rowwise().sum();
    return white.cwiseQuotient(sums).asDiagonal() * m;
}

Eigen::Matrix3f colorMatrixFromForward(const Eigen::Matrix3f & forward, float temperature,
    const Eigen::Vector3f & neutral)
{
    const Eigen::Matrix3f to_pcs = BradfordCromaticAdaptationMatrix(
        xy2XYZ(CCT2xy(temperature)), xy2XYZ(D50_white_xy));
    return neutral.asDiagonal() * forward.inverse() * to_pcs;
}

bool loadCameraLook(const std::string & file, const std::string & camera_name,
    const CameraProfile & base, CameraProfile & profile)
{
    try
    {
        const cv::FileStorage storage(file, cv::FileStorage::READ | cv::FileStorage::FORMAT_JSON);
        if (!storage.isOpened())
            return false;
        const cv::FileNode root = storage.root();
        if (!listsCamera(root["cameras"], camera_name))
            return false;

        const std::vector<float> matrix = numbers(root["matrix_cam_wb_to_srgb"], 9);
        const Eigen::Matrix3f forward = forwardMatrixFromSrgb(
            Eigen::Map<const Eigen::Matrix<float, 3, 3, Eigen::RowMajor>>(matrix.data()));
        if (!forward.allFinite() || std::abs(forward.determinant()) < 1e-4f)
            throw std::runtime_error("singular matrix");

        CameraProfile result;
        result.name = "Camera look";
        if (!root["picture_style"].empty())
            result.name += ": " + root["picture_style"].string();
        if (root["quality"].string() != "good")
            result.name += " (provisional)";
        result.look = readLook(root);
        if (!root["hue_sat_map"].empty())
            result.hue_sat_map.push_back(readHueSatMap(root["hue_sat_map"]));
        result.calibration_temperatures = base.calibration_temperatures;
        for (size_t i = 0; i < base.T_ColorMatrices.size(); ++i)
        {
            const float temperature = base.calibration_temperatures.at(i);
            if (temperature <= 0.0f)
                return false;
            const Eigen::Vector3f neutral = base.T_ColorMatrices[i] * xy2XYZ(CCT2xy(temperature));
            result.T_ColorMatrices.push_back(colorMatrixFromForward(forward, temperature, neutral));
            result.T_ForwardMatrices.push_back(forward);
            result.T_CameraCalibrations.push_back(Eigen::Matrix3f::Identity());
        }
        result.T_AB = Eigen::Matrix3f::Identity();
        result.total_baseline_exposure = 0.0f;
        profile = result;
        return true;
    }
    catch (const std::exception & e)
    {
        std::cerr << "Ignoring camera profile " << file << ": " << e.what() << std::endl;
        return false;
    }
}

bool findCameraLook(const std::string & directory, const std::string & camera_name,
    const CameraProfile & base, CameraProfile & profile)
{
    namespace fs = boost::filesystem;
    std::vector<std::string> files;
    boost::system::error_code error;
    for (fs::directory_iterator it(directory, error), end; !error && it != end; it.increment(error))
        if (it->path().extension() == ".json")
            files.push_back(it->path().string());
    std::sort(files.begin(), files.end());
    return std::any_of(files.begin(), files.end(), [&](const std::string & file) {
        return loadCameraLook(file, camera_name, base, profile);
    });
}
}
