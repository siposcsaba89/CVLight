#include "CVLight/highlights.h"

#include <algorithm>
#include <cmath>
#include <vector>
#include <Eigen/Dense>
#include <napalm/gen/programs/highlights.h>
#include "xtrans_table.h"
#include <strips.h>

namespace cvl
{
namespace
{
using Region = napalm::ImgRegion;

constexpr int32_t CELL = 16;
constexpr int32_t GROUP = 16;
constexpr float CLIPPED = 0.99f; /// leaves room for the noise of clipped pixels
constexpr float ENOUGH = 8.0f; /// this many bright places tell the colour of a cell
constexpr float BLACK_16_BIT = 8192.0f / 65535.0f; /// the local values of the demosaic, so nothing is rounded twice
constexpr float RANGE_16_BIT = 57343.0f / 65535.0f;

/// Colours times their weight, and the weight. Rows are stored one after another.
struct Colours
{
    int32_t columns = 0;
    int32_t rows = 0;
    std::vector<Eigen::Vector3f> cells;

    const Eigen::Vector3f & at(int32_t column, int32_t row) const
    {
        return cells[size_t(std::clamp(row, 0, rows - 1)) * columns + std::clamp(column, 0, columns - 1)];
    }
};

/// Cells without a colour get it from the cells around, which are found in smaller and smaller images.
void fillGaps(Colours & colours)
{
    if (colours.columns == 1 && colours.rows == 1)
    {
        Eigen::Vector3f & only = colours.cells[0];
        only = only.z() > 0.0f ? Eigen::Vector3f(only / only.z()) : Eigen::Vector3f(0.0f, 0.0f, 1.0f);
        return;
    }
    Colours smaller{(colours.columns + 1) / 2, (colours.rows + 1) / 2, {}};
    for (int32_t row = 0; row < smaller.rows; ++row)
        for (int32_t column = 0; column < smaller.columns; ++column)
        {
            Eigen::Vector3f sum = Eigen::Vector3f::Zero();
            for (int32_t i = 0; i < 4; ++i)
                if (const int32_t x = column * 2 + i % 2, y = row * 2 + i / 2; x < colours.columns && y < colours.rows)
                    sum += colours.at(x, y);
            smaller.cells.push_back(sum / std::max(sum.z(), 1.0f));
        }
    fillGaps(smaller);
    for (int32_t row = 0; row < colours.rows; ++row)
        for (int32_t column = 0; column < colours.columns; ++column)
        {
            Eigen::Vector3f & cell = colours.cells[size_t(row) * colours.columns + column];
            const int32_t x = column / 2, y = row / 2;
            const int32_t next_x = column % 2 == 0 ? x - 1 : x + 1, next_y = row % 2 == 0 ? y - 1 : y + 1;
            cell += (1.0f - cell.z()) * (0.5625f * smaller.at(x, y) + 0.1875f * smaller.at(next_x, y) +
                0.1875f * smaller.at(x, next_y) + 0.0625f * smaller.at(next_x, next_y));
        }
}

std::vector<uint32_t> withNeighbours(const std::vector<uint32_t> & cells, int32_t columns, int32_t rows)
{
    std::vector<uint32_t> result(cells.size(), 0);
    for (int32_t row = 0; row < rows; ++row)
        for (int32_t column = 0; column < columns; ++column)
            if (cells[size_t(row) * columns + column])
                for (int32_t y = std::max(row - 1, 0); y <= std::min(row + 1, rows - 1); ++y)
                    for (int32_t x = std::max(column - 1, 0); x <= std::min(column + 1, columns - 1); ++x)
                        result[size_t(y) * columns + x] = 1;
    return result;
}
}

std::array<float, 3> Highlights::Photo::scales() const
{
    return {multipliers[0] / brightest, multipliers[1] / brightest, multipliers[2] / brightest};
}

class Highlights::Private
{
public:
    explicit Private(napalm::Context & ctx) : ctx(ctx), steps(*napalm::ProgramStore::create(&ctx)), strips(ctx) {}

    void repair(const Photo & photo, napalm::Img & output, Region first, const HotPixels & hot_pixels, float scale, float offset,
        bool is_balanced)
    {
        Region size = photo.linear->img_size;
        Region cells = size.getBlocks(CELL, CELL);
        const auto & multipliers = photo.multipliers;
        const auto table = xtransTable(photo.mosaic);
        steps("highlight_repair")(0, output.img_size.getBlocks(GROUP, GROUP), Region(GROUP, GROUP), *photo.linear, output,
            *photo.areas->colours, cells.x, cells.y, first.x, first.y, size.x, size.y, int32_t(photo.mosaic.pattern), table[0],
            table[1], table[2], photo.black, CLIPPED, multipliers[0], multipliers[1], multipliers[2], hot_pixels.noise_scale,
            hot_pixels.noise_offset, hot_pixels.limit, scale, offset, int32_t(is_balanced));
    }

    napalm::Context & ctx;
    napalm::gen::highlights steps;
    Strips strips;
};

Highlights::Highlights(napalm::Context & ctx) : m_private(std::make_unique<Private>(ctx)) {}

Highlights::~Highlights() = default;

Highlights::Areas Highlights::findAreas(const Photo & photo)
{
    Region size = photo.linear->img_size;
    Region cells = size.getBlocks(CELL, CELL);
    const size_t count = size_t(cells.x) * cells.y;
    const std::unique_ptr<napalm::Buffer> found(m_private->ctx.createBuffer(count * 4 * sizeof(float)));
    const auto & multipliers = photo.multipliers;
    const auto find = [&](const char * kernel, auto... pattern) {
        m_private->steps(kernel)(0, cells.getBlocks(GROUP, GROUP), Region(GROUP, GROUP), *photo.linear, *found, cells.x, cells.y, size.x,
            size.y, pattern..., photo.black, CLIPPED, multipliers[0], multipliers[1], multipliers[2]);
    };
    if (photo.mosaic.pattern == color::MosaicInfo::PATTERN_XTRANS)
    {
        const auto table = xtransTable(photo.mosaic);
        find("highlight_colours_xtrans", table[0], table[1], table[2]);
    }
    else
        find("highlight_colours", int32_t(photo.mosaic.pattern));
    const std::unique_ptr<napalm::Buffer> found_clipped(m_private->ctx.createBuffer(count * sizeof(uint32_t)));
    m_private->steps("highlight_clipped")(0, cells, Region(CELL, CELL), *photo.linear, *found_clipped, cells.x, photo.black, CLIPPED);
    std::vector<Eigen::Vector4f> sums(count);
    found->read(sums.data());
    std::vector<uint32_t> clipped(count);
    found_clipped->read(clipped.data());

    Colours colours{cells.x, cells.y, {}};
    for (const Eigen::Vector4f & sum : sums)
    {
        const float weight = std::min(sum.w() / ENOUGH, 1.0f);
        const bool is_usable = weight > 0.0f && sum.head<3>().minCoeff() > 0.0f;
        colours.cells.push_back(is_usable ?
            Eigen::Vector3f(weight * std::log(sum.y() / sum.x()), weight * std::log(sum.z() / sum.x()), weight) :
            Eigen::Vector3f(0.0f, 0.0f, 0.0f));
    }
    fillGaps(colours);

    std::vector<Eigen::Vector2f> ratios;
    for (const Eigen::Vector3f & cell : colours.cells)
        ratios.push_back(cell.head<2>());
    Areas areas;
    areas.colours.reset(m_private->ctx.createBuffer(ratios.size() * sizeof(ratios[0]), napalm::MEM_FLAG_READ_ONLY));
    areas.colours->write(ratios.data());
    if (std::ranges::find(clipped, 1u) == clipped.end())
        return areas;

    clipped = withNeighbours(clipped, cells.x, cells.y);
    areas.clipped.reset(m_private->ctx.createBuffer(count * sizeof(uint32_t), napalm::MEM_FLAG_READ_ONLY));
    areas.clipped->write(clipped.data());
    for (auto row = clipped.begin(); row != clipped.end(); row += cells.x)
        areas.clipped_rows.push_back(std::find(row, row + cells.x, 1u) != row + cells.x);
    return areas;
}

void Highlights::repair(const Photo & photo, napalm::Img & output, Region first, const HotPixels & hot_pixels)
{
    m_private->repair(photo, output, first, 
        {hot_pixels.noise_scale / photo.brightest, hot_pixels.noise_offset / (photo.brightest * photo.brightest), hot_pixels.limit},
        photo.brightest, 0.0f, false);
}

void Highlights::demosaic(const Photo & photo, napalm::Img & output, RGBLinearize & demosaic, float output_black)
{
    const std::unique_ptr<napalm::Img> balanced(m_private->ctx.createImg(
        napalm::ImgFormat(napalm::IMG_CHANNEL_FORMAT_R, napalm::DATA_TYPE_UNORM_INT16), photo.linear->img_size));
    m_private->repair(photo, *balanced, Region(0, 0), {}, RANGE_16_BIT, BLACK_16_BIT, true);
    const float green = photo.multipliers[1] / photo.brightest;
    demosaic.demosaic(balanced.get(), &output, photo.mosaic, {.black = BLACK_16_BIT, .output_black = output_black,
        .noise_scale = photo.noise_scale * green, .noise_offset = photo.noise_offset * green * green, .curve = photo.curve * green});
    m_private->ctx.finish(0);
}

void Highlights::markBlown(const Photo & photo, napalm::Img & demosaiced)
{
    const Areas & areas = *photo.areas;
    if (!areas.clipped)
        return;
    const auto table = xtransTable(photo.mosaic);
    const int32_t columns = Region(demosaiced.img_size).getBlocks(CELL, CELL).x;
    const auto mark = [&](const napalm::Img & strip, Region size, int32_t first_row) {
        m_private->steps("highlight_mark")(0, size.getBlocks(GROUP, GROUP), Region(GROUP, GROUP), *photo.linear, strip, demosaiced,
            *areas.clipped, columns, first_row, int32_t(photo.mosaic.pattern), table[0], table[1], table[2], photo.black, CLIPPED);
    };
    const auto has_clipped = [&](int32_t first_row, int32_t rows) {
        const auto first = areas.clipped_rows.begin() + first_row / CELL;
        const auto last = areas.clipped_rows.begin() + (first_row + rows - 1) / CELL + 1;
        return std::find(first, last, true) != last;
    };
    m_private->strips.change(demosaiced, mark, has_clipped);
}
}
