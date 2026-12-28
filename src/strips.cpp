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

void Strips::forEach(napalm::ImgRegion whole, const napalm::ImgFormat & format, const Change & work)
{
    const std::unique_ptr<napalm::Img> strip(m_ctx.createImg(format, napalm::ImgRegion(whole.x, std::min(ROWS, whole.y))));
    for (int32_t first_row = 0; first_row < whole.y; first_row += ROWS)
        work(*strip, napalm::ImgRegion(whole.x, std::min(ROWS, whole.y - first_row)), first_row);
}

void Strips::change(const napalm::Img & photo, const Change & change, const Needed & needed)
{
    forEach(photo.img_size, photo.format, [&](const napalm::Img & strip, napalm::ImgRegion size, int32_t first_row) {
        if (needed && !needed(first_row, size.y))
            return;
        m_steps("strip_copy")(0, size.getBlocks(GROUP, GROUP), napalm::ImgRegion(GROUP, GROUP), photo, strip, first_row);
        change(strip, size, first_row);
    });
}
}
