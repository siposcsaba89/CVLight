#pragma once

#include <cstdint>
#include <functional>
#include <napalm/napalm.h>
#include <napalm/gen/programs/strips.h>

namespace cvl
{
/// Work on a photo that needs an image between two kernels, which holds only a few rows here.
class Strips
{
public:
    using Change = std::function<void(const napalm::Img & strip, napalm::ImgRegion size, int32_t first_row)>;
    using Needed = std::function<bool(int32_t first_row, int32_t rows)>;

    explicit Strips(napalm::Context & ctx);
    /// The strip is empty at first.
    void forEach(napalm::ImgRegion whole, const napalm::ImgFormat & format, const Change & work);
    /// Lets a kernel change a photo in place. The result is undefined when a kernel gets the same image to read and to write, so it reads
    /// the strip, a copy. It writes only the rows of the photo that are in the strip. Strips that are not needed are left out.
    void change(const napalm::Img & photo, const Change & change, const Needed & needed = {});
private:
    napalm::Context & m_ctx;
    napalm::gen::strips m_steps;
};
}
