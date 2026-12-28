#include <strips.h>

#include <algorithm>
#include <memory>

namespace cvl
{
namespace
{
constexpr int32_t GROUP = 16;
constexpr int32_t ROWS = 16 * GROUP;
}

Strips::Strips(napalm::Context & ctx) : m_ctx(ctx), m_steps(*napalm::ProgramStore::create(&ctx)) {}

void Strips::forEach(const napalm::Img & photo, const Change & change)
{
    const napalm::ImgRegion whole = photo.img_size;
    const std::unique_ptr<napalm::Img> strip(m_ctx.createImg(photo.format, napalm::ImgRegion(whole.x, std::min(ROWS, whole.y))));
    for (int32_t first_row = 0; first_row < whole.y; first_row += ROWS)
    {
        napalm::ImgRegion size(whole.x, std::min(ROWS, whole.y - first_row));
        m_steps("strip_copy")(0, size.getBlocks(GROUP, GROUP), napalm::ImgRegion(GROUP, GROUP), photo, *strip, first_row);
        change(*strip, size, first_row);
    }
}
}
