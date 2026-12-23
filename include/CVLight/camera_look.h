#pragma once

#include <string>
#include <color/profile.h>

namespace cvl
{
/// Searches the directory for a profile written by tools/profile_fit that lists the camera.
/// The white balance calibration is taken over from base. Returns false when nothing usable is found.
bool findCameraLook(const std::string & directory, const std::string & camera_name,
    const color::CameraProfile & base, color::CameraProfile & profile);

bool loadCameraLook(const std::string & file, const std::string & camera_name,
    const color::CameraProfile & base, color::CameraProfile & profile);
}
