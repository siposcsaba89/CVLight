#pragma once

#include <cstdint>
#include <functional>
#include <napalm/napalm.h>
#include <napalm/gen/programs/strips.h>

namespace cvl
{
/// Lets a kernel change a photo in place. The result is undefined when a kernel gets the same image to read and to write, so it reads
/// a copy of a few rows.
class Strips
{
public:
    using Change = std::function<void(const napalm::Img & strip, napalm::ImgRegion size, int32_t first_row)>;

    explicit Strips(napalm::Context & ctx);
    /// The change writes only the rows of the photo that are in the strip.
    void forEach(const napalm::Img & photo, const Change & change);
private:
    napalm::Context & m_ctx;
    napalm::gen::strips m_steps;
};
}
