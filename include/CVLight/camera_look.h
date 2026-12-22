#pragma once

#include <string>
#include <vector>
#include "CVLight/raw.h"

namespace cvl
{
/// White-balanced camera RGB to PCS (D50) from a white-balanced camera RGB to linear sRGB matrix.
Eigen::Matrix3f forwardMatrixFromSrgb(const Eigen::Matrix3f & camera_to_srgb);

/// XYZ to camera matrix that maps the white of the given temperature onto the given camera neutral.
Eigen::Matrix3f colorMatrixFromForward(const Eigen::Matrix3f & forward, float temperature,
    const Eigen::Vector3f & neutral);

/// Searches the directory for a profile written by tools/profile_fit that lists the camera.
/// The white balance calibration is taken over from base. Returns false when nothing usable is found.
bool findCameraLook(const std::string & directory, const std::string & camera_name,
    const CameraProfile & base, CameraProfile & profile);

bool loadCameraLook(const std::string & file, const std::string & camera_name,
    const CameraProfile & base, CameraProfile & profile);
}
