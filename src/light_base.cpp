#include "CVLight/light_base.h"

#include <algorithm>
#include <utility>
#include <napalm/gen/programs/light_base.h>

namespace cvl
{
namespace
{
constexpr int32_t LONGEST_SIDE = 768;
constexpr int32_t GROUP = 16;
}

class LightBase::Private
{
public:
    explicit Private(napalm::Context & ctx) : ctx(ctx), steps(*napalm::ProgramStore::create(&ctx)) {}

    napalm::Context & ctx;
    napalm::gen::light_base steps;
};

LightBase::LightBase(napalm::Context & ctx) : m_private(std::make_unique<Private>(ctx)) {}

LightBase::~LightBase() = default;

int32_t LightBase::cellSize(const napalm::ImgRegion & photo)
{
    return (std::max(photo.x, photo.y) + LONGEST_SIDE - 1) / LONGEST_SIDE;
}

std::unique_ptr<napalm::Img> LightBase::calculate(const napalm::Img & photo, const std::array<float, 3> & scales, float limit, float black)
{
    const int32_t cell = cellSize(photo.img_size);
    const napalm::ImgRegion size((photo.img_size.x + cell - 1) / cell, (photo.img_size.y + cell - 1) / cell);
    const napalm::ImgRegion group(GROUP, GROUP);
    napalm::ImgRegion whole = size;
    const napalm::ImgRegion groups = whole.getBlocks(GROUP, GROUP);
    const auto create = [&] {
        return std::unique_ptr<napalm::Img>(m_private->ctx.createImg(
            napalm::ImgFormat(napalm::IMG_CHANNEL_FORMAT_RGBA, napalm::DATA_TYPE_FLOAT), size));
    };
    std::unique_ptr<napalm::Img> current = create(), other = create();
    const auto smooth = [&] {
        m_private->steps("light_base_smooth")(0, groups, group, *current, *other, 1, 0);
        m_private->steps("light_base_smooth")(0, groups, group, *other, *current, 0, 1);
    };
    m_private->steps("light_base_reduce")(0, groups, group, photo, *current, WEIGHTS[0] * scales[0], WEIGHTS[1] * scales[1],
        WEIGHTS[2] * scales[2], limit, black, cell);
    smooth();
    m_private->steps("light_base_line")(0, groups, group, *current, *other);
    std::swap(current, other);
    smooth();
    m_private->ctx.finish(0);
    return current;
}
}
