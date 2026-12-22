#pragma once

#include "raw_light/raw_light.h"
#include <rawdecode/rawdecode.h>

namespace rl
{
RawFileLoaderStatus toLoaderStatus(rawdecode::Status status);
const rawdecode::Preview * selectPreview(const rawdecode::Info & info, int preferred_width);
cv::Mat decodeJpegRgb(const std::vector<uint8_t> & jpeg);
/// Fills everything except the pixel data.
void fillRawImage(const rawdecode::Info & info, RawImage & image);
}
