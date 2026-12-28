#include "CVLight/retouch.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <vector>
#include <napalm/gen/programs/retouch.h>

namespace cvl
{
namespace
{
constexpr int32_t GROUP = 16;
constexpr int32_t SECTORS = 64;
constexpr size_t TERMS = 5;

const napalm::ImgRegion BOX_GROUP(GROUP, GROUP);

napalm::ImgRegion groupsOf(const Retouch::Box & box)
{
    return napalm::ImgRegion(box.width, box.height).getBlocks(GROUP, GROUP);
}
}

class Retouch::Private
{
public:
    explicit Private(napalm::Context & ctx) :
        ctx(ctx), steps(*napalm::ProgramStore::create(&ctx)), border(ctx.createBuffer(SECTORS * 4 * sizeof(float))),
        correction(ctx.createBuffer(TERMS * 4 * sizeof(float)))
    {
    }

    static void makeRoom(napalm::Context & ctx, std::unique_ptr<napalm::Buffer> & buffer, size_t size)
    {
        if (buffer && buffer->buff_size >= size)
            return;
        buffer.reset();
        buffer.reset(ctx.createBuffer(size));
    }

    napalm::Context & ctx;
    napalm::gen::retouch steps;
    std::unique_ptr<napalm::Buffer> border;
    std::unique_ptr<napalm::Buffer> correction;
    std::unique_ptr<napalm::Buffer> spots;
    std::unique_ptr<napalm::Buffer> patch;
};

Retouch::Retouch(napalm::Context & ctx) : m_private(std::make_unique<Private>(ctx)) {}

Retouch::~Retouch() = default;

float Retouch::reach(float radius)
{
    return radius + std::clamp(radius * 0.25f, 1.5f, 24.0f);
}

float Retouch::border(float radius)
{
    return reach(radius) + std::clamp(radius * 0.3f, 3.0f, 24.0f);
}

Retouch::Box Retouch::changedBox(const Spot & spot, const napalm::ImgRegion & photo)
{
    const float distance = reach(spot.radius);
    const int32_t left = std::max(int32_t(std::floor(spot.x - distance)), 0), top = std::max(int32_t(std::floor(spot.y - distance)), 0);
    const int32_t right = std::min(int32_t(std::ceil(spot.x + distance)), photo.x);
    const int32_t bottom = std::min(int32_t(std::ceil(spot.y + distance)), photo.y);
    return {left, top, right - left, bottom - top};
}

size_t Retouch::savedSize(const Box & box)
{
    return size_t(box.width) * box.height * 2 * sizeof(uint32_t);
}

void Retouch::save(const napalm::Img & photo, const Box & box, napalm::Buffer & saved)
{
    m_private->steps("retouch_save")(0, groupsOf(box), BOX_GROUP, photo, saved, box.left, box.top, box.width, box.height);
}

void Retouch::restore(napalm::Img & photo, const Box & box, const napalm::Buffer & saved)
{
    m_private->steps("retouch_load")(0, groupsOf(box), BOX_GROUP, saved, photo, box.left, box.top, box.width, box.height);
}

void Retouch::repair(napalm::Img & photo, std::span<const Spot> spots, float black)
{
    if (spots.empty())
        return;
    std::vector<std::array<float, 4>> places;
    for (const Spot & spot : spots)
        places.push_back({spot.x, spot.y, reach(spot.radius), 0.0f});
    const size_t bytes = places.size() * sizeof(places.front());
    Private::makeRoom(m_private->ctx, m_private->spots, bytes);
    m_private->spots->write(places.data(), 0, bytes);

    const napalm::Img & source = photo;
    const int32_t count = int32_t(spots.size());
    for (int32_t i = 0; i < count; ++i)
    {
        const Spot & spot = spots[size_t(i)];
        const Box box = changedBox(spot, photo.img_size);
        const float inner = reach(spot.radius), outer = border(spot.radius);
        Private::makeRoom(m_private->ctx, m_private->patch, savedSize(box));
        m_private->steps("retouch_border")(0, napalm::ImgRegion(1), napalm::ImgRegion(SECTORS), source, *m_private->spots, *m_private->border, i, count,
            spot.across, spot.down, inner, outer, black);
        m_private->steps("retouch_fit")(0, napalm::ImgRegion(1), napalm::ImgRegion(1), *m_private->border, *m_private->correction);
        m_private->steps("retouch_patch")(0, groupsOf(box), BOX_GROUP, source, *m_private->correction, *m_private->patch,
            box.left, box.top, box.width, box.height, spot.across, spot.down, spot.x, spot.y, spot.radius, inner, 0.5f * (inner + outer), black);
        restore(photo, box, *m_private->patch);
    }
}
}
