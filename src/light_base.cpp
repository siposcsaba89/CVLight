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
constexpr float SMALLEST_VARIANCE = 0.003f; /// of the root of the exposed brightness
}

class LightBase::Private
{
public:
    explicit Private(napalm::Context & ctx) : ctx(ctx), steps(*napalm::ProgramStore::create(&ctx)) {}

    std::unique_ptr<napalm::Img> create(const napalm::ImgRegion & size)
    {
        return std::unique_ptr<napalm::Img>(ctx.createImg(
            napalm::ImgFormat(napalm::IMG_CHANNEL_FORMAT_RGBA, napalm::DATA_TYPE_FLOAT), size));
    }

    void smooth(napalm::Img & image, napalm::Img & between)
    {
        const napalm::ImgRegion group(GROUP, GROUP);
        const napalm::ImgRegion groups = image.img_size.getBlocks(group);
        steps("light_base_smooth")(0, groups, group, image, between, 1, 0);
        steps("light_base_smooth")(0, groups, group, between, image, 0, 1);
    }

    napalm::Context & ctx;
    napalm::gen::light_base steps;
};

LightBase::LightBase(napalm::Context & ctx) : m_private(std::make_unique<Private>(ctx)) {}

LightBase::~LightBase() = default;

int32_t LightBase::cellSize(const napalm::ImgRegion & photo)
{
    return (std::max(photo.x, photo.y) + LONGEST_SIDE - 1) / LONGEST_SIDE;
}

std::unique_ptr<napalm::Img> LightBase::measure(const napalm::Img & photo, const std::array<float, 3> & scales, float limit, float black)
{
    const int32_t cell = cellSize(photo.img_size);
    napalm::ImgRegion size((photo.img_size.x + cell - 1) / cell, (photo.img_size.y + cell - 1) / cell);
    const napalm::ImgRegion group(GROUP, GROUP);
    std::unique_ptr<napalm::Img> result = m_private->create(size), between = m_private->create(size);
    m_private->steps("light_base_reduce")(0, size.getBlocks(group), group, photo, *result, WEIGHTS[0] * scales[0], WEIGHTS[1] * scales[1],
        WEIGHTS[2] * scales[2], limit, black, cell);
    m_private->smooth(*result, *between);
    m_private->ctx.finish(0);
    return result;
}

std::unique_ptr<napalm::Img> LightBase::calculate(const napalm::Img & measured, float exposure)
{
    napalm::ImgRegion size = measured.img_size;
    const napalm::ImgRegion group(GROUP, GROUP);
    std::unique_ptr<napalm::Img> result = m_private->create(size), between = m_private->create(size);
    m_private->steps("light_base_line")(0, size.getBlocks(group), group, measured, *result, SMALLEST_VARIANCE / exposure);
    m_private->smooth(*result, *between);
    m_private->ctx.finish(0);
    return result;
}
}
