#include "CVLight/camera_look.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <iostream>
#include <stdexcept>
#include <boost/filesystem.hpp>
#include <opencv2/core.hpp>
#include <color/camera_look.h>

namespace cvl
{
namespace
{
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

color::HueSatMap readHueSatMap(const cv::FileNode & node)
{
    const std::vector<float> dims = numbers(node["dims"], 3);
    for (float d : dims)
        if (d < 1.0f || d > MAX_DIVISIONS)
            throw std::runtime_error("bad hue/sat map size");
    color::HueSatMap map;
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

template <size_t N>
void readArray(const cv::FileNode & node, std::array<float, N> & values)
{
    std::ranges::copy(numbers(node, N), values.begin());
}

color::CameraLookData readLook(const cv::FileNode & root)
{
    color::CameraLookData data;
    if (!root["picture_style"].empty())
        data.picture_style = root["picture_style"].string();
    data.provisional = root["quality"].string() != "good";
    data.camera_to_srgb = Eigen::Map<const Eigen::Matrix<float, 3, 3, Eigen::RowMajor>>(
        numbers(root["matrix_cam_wb_to_srgb"], 9).data());
    data.curve_x = numbers(root["tone_curve"]["x"]);
    data.curve_y = numbers(root["tone_curve"]["y"], data.curve_x.size());
    const cv::FileNode stage = root["colour_stage"];
    if (!stage.empty())
    {
        data.colour_stage.emplace();
        readArray(stage["luma_weights"], data.colour_stage->luma_weights);
        readArray(stage["chroma_matrix_cb_cr"], data.colour_stage->chroma_matrix);
        readArray(stage["saturation"]["luma"], data.colour_stage->saturation_luma);
        readArray(stage["saturation"]["gain"], data.colour_stage->saturation_gain);
    }
    if (!root["hue_sat_map"].empty())
        data.hue_sat_map = readHueSatMap(root["hue_sat_map"]);
    return data;
}

bool listsCamera(const cv::FileNode & cameras, const std::string & camera_name)
{
    for (const cv::FileNode & camera : cameras)
        if (camera.isString() && camera.string() == camera_name)
            return true;
    return false;
}
}

bool loadCameraLook(const std::string & file, const std::string & camera_name,
    const color::CameraProfile & base, color::CameraProfile & profile)
{
    try
    {
        const cv::FileStorage storage(file, cv::FileStorage::READ | cv::FileStorage::FORMAT_JSON);
        if (!storage.isOpened())
            return false;
        const cv::FileNode root = storage.root();
        if (!listsCamera(root["cameras"], camera_name))
            return false;

        const auto result = color::makeCameraLookProfile(readLook(root), base);
        if (!result)
            throw std::runtime_error(result.error());
        profile = *result;
        return true;
    }
    catch (const std::exception & e)
    {
        std::cerr << "Ignoring camera profile " << file << ": " << e.what() << std::endl;
        return false;
    }
}

bool findCameraLook(const std::string & directory, const std::string & camera_name,
    const color::CameraProfile & base, color::CameraProfile & profile)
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
