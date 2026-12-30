#include "CVLight/detail.h"

#include <algorithm>
#include <cmath>
#include <optional>
#include <vector>
#include <napalm/gen/programs/detail.h>
#include <napalm/gen/programs/detail_dct.h>
#include <color/mosaic.h>
#include <strips.h>

namespace cvl
{
namespace
{
using Image = std::unique_ptr<napalm::Img>;
using Buffer = std::unique_ptr<napalm::Buffer>;
using Region = napalm::ImgRegion;

constexpr int32_t MARGIN = 96;
constexpr int32_t ALIGNMENT = 32; /// the blocks of all three sizes start at the same places in every tile
constexpr int32_t SMALL = 8; /// the image for the coarse colours is this many times smaller
constexpr int32_t FINE_LEVELS = 3; /// of the colours, in the tiles
constexpr int32_t LEVELS = 7;
constexpr std::array<int32_t, LEVELS> ENERGY_STEPS{1, 1, 2, 1, 1, 2, 4}; /// in pixels of the image the level works on
constexpr int32_t GROUP = 16;
constexpr float NOTHING = -1e9f;

constexpr int32_t WAVELET = 0, GAUSS = 3, MEAN = 8; /// where the weights start
constexpr int32_t MEAN_RADIUS = 6;
constexpr int32_t BLUR_RADIUS = 4; /// before the sharpening
constexpr int32_t EDGE_REACH = 2; /// of the median against false colours
constexpr int32_t LARGEST_SHIFT = 24; /// of red and blue by the lens, with the pixels between which it is read
constexpr int32_t KEPT_EDGE = MARGIN - EDGE_REACH - LARGEST_SHIFT; /// of the tile that the clean colours do not need
constexpr std::array<int32_t, DetailNoise::SCALES> BLOCK_EDGES{40, 8, 0}; /// the same for the block filter, in pixels of each size

/// The same for the levels of the colours. A level reads 2 steps around what the next one needs.
constexpr int32_t colourEdge(int32_t level)
{
    const int32_t next = level + 1 < FINE_LEVELS ? colourEdge(level + 1) - (4 << level) : KEPT_EDGE;
    return std::min(KEPT_EDGE - 2 * ENERGY_STEPS[level], next);
}

std::vector<float> blurWeights()
{
    std::vector<float> weights{0.375f, 0.25f, 0.0625f};
    float sum = 0.0f;
    std::array<float, 5> gauss;
    for (int i = 0; i < 5; ++i)
    {
        gauss[i] = std::exp(-0.5f * float(i * i));
        sum += i == 0 ? gauss[i] : 2.0f * gauss[i];
    }
    for (const float value : gauss)
        weights.push_back(value / sum);
    const std::array<float, 5> level{0.0625f, 0.25f, 0.375f, 0.25f, 0.0625f};
    std::array<float, 2 * MEAN_RADIUS + 1> two_levels{};
    for (int i = 0; i < 5; ++i)
        for (int j = 0; j < 5; ++j)
            two_levels[i + 2 * j] += level[i] * level[j];
    weights.insert(weights.end(), two_levels.begin() + MEAN_RADIUS, two_levels.end());
    return weights;
}
}

class Detail::Private
{
public:
    explicit Private(napalm::Context & ctx) :
        ctx(ctx), steps(*napalm::ProgramStore::create(&ctx)), blocks(*napalm::ProgramStore::create(&ctx)), strips(ctx)
    {
    }

    /// One size of the brightness.
    struct Scale
    {
        Image input, variance, pilot, clean, work;
    };

    struct Images
    {
        Image mosaic, colours, mean;
        std::array<Image, 2> smooth;
        Image taken, blurred, work;
        std::array<Image, 4> grain;
        std::array<Scale, DetailNoise::SCALES> scales;
        Buffer kept;
        std::array<Image, 2> small_smooth;
        Image small_colours, small_mean, small_taken, small_change;
        Buffer small_kept;
        Buffer squares, block_weights; /// of the block filter
        Buffer noise, weights, blocks, settings, fringes, fringes_left;
    };

    Image image(napalm::ImgChannelFormat channels, Region size) const
    {
        return Image(ctx.createImg(napalm::ImgFormat(channels, napalm::DATA_TYPE_FLOAT), size));
    }

    Buffer buffer(const std::vector<float> & values) const
    {
        Buffer result(ctx.createBuffer(values.size() * sizeof(float), napalm::MEM_FLAG_READ_ONLY));
        result->write(values.data());
        return result;
    }

    template <typename... Arguments>
    void run(const char * kernel, Region size, Arguments &&... arguments)
    {
        steps(kernel)(0, size.getBlocks(GROUP, GROUP), Region(GROUP, GROUP), std::forward<Arguments>(arguments)...);
    }

    void blur(const napalm::Img & input, napalm::Img & between, napalm::Img & output, int32_t first_weight, int32_t radius, int32_t step,
        int32_t edge = 0)
    {
        run("detail_blur", output.img_size, input, between, *images->weights, first_weight, radius, step, 0, std::max(edge - radius * step, 0));
        run("detail_blur", output.img_size, between, output, *images->weights, first_weight, radius, 0, step, edge);
    }

    /// Pixels up to this edge of the image are not cleaned. It is a multiple of 8.
    void filterBlocks(Scale & scale, int32_t index, int32_t edge)
    {
        const auto pass = [&](const char * clean, const char * add, const napalm::Img & pilot, napalm::Img & output, int32_t step, float limit,
                              int32_t edge) {
            Region size(output.img_size.x - 2 * edge, output.img_size.y - 2 * edge);
            Region count(size.x / step + 3 - step / 4, size.y / step + 3 - step / 4);
            blocks(clean)(0, count.getBlocks(16, 16), Region(8, 4), *scale.input, *scale.variance, pilot, *images->squares,
                *images->block_weights, *images->blocks, index * 128, limit, edge, count.x, count.y);
            blocks(add)(0, size.getBlocks(2 * GROUP, 2 * GROUP), Region(GROUP, GROUP), *images->squares, *images->block_weights,
                output, edge, count.x, count.y);
        };
        pass("detail_dct_first", "detail_dct_add_first", *scale.input, *scale.pilot, 4, values.threshold * values.threshold, std::max(edge - 8, 0));
        pass("detail_dct_second", "detail_dct_add_second", *scale.pilot, *scale.clean, 2, values.second_pass, edge);
    }

    void cleanBrightness()
    {
        auto & scales = images->scales;
        for (size_t i = 0; i < scales.size(); ++i)
        {
            if (i > 0)
            {
                run("detail_half", scales[i].input->img_size, *scales[i - 1].input, *scales[i].input);
                run("detail_half", scales[i].variance->img_size, *scales[i - 1].variance, *scales[i].variance);
            }
            filterBlocks(scales[i], int32_t(i), BLOCK_EDGES[i]);
        }
        for (size_t i = scales.size() - 1; i > 0; --i)
        {
            Scale & coarse = scales[i];
            Scale & fine = scales[i - 1];
            run("detail_difference", coarse.work->img_size, *fine.clean, *coarse.clean, *coarse.work);
            blur(*coarse.work, *coarse.pilot, *coarse.input, GAUSS, 4, 1);
            run("detail_add_larger", fine.work->img_size, *fine.clean, *coarse.input, *fine.work);
            std::swap(fine.clean, fine.work);
        }
    }

    void colourLevel(int32_t level, int32_t step, const napalm::Img & input, napalm::Img & smooth, napalm::Img & mean, napalm::Img & taken, napalm::Buffer & kept,
        int32_t edge = 0, int32_t kept_edge = 0)
    {
        run("detail_colour_level", taken.img_size, input, mean, smooth, taken, *images->noise, level, step, values.colour_strength,
            values.colour_range_brightness, values.colour_range, edge);
        run("detail_colour_keep", taken.img_size, taken, mean, kept, *images->noise, level, ENERGY_STEPS[level], values.colour_strength,
            values.colour_limits[level], kept_edge);
    }

    /// What a tile stores of the photo.
    struct Part
    {
        Region first, size;
    };

    void demosaicPart(Region first, const napalm::Img & linear, float black, float white, const color::MosaicInfo & mosaic,
        RGBLinearize & demosaic);
    /// Everything of a tile but the last step, store().
    void calculateTile(const Part & part, const napalm::Img & linear, float black, float white, const color::MosaicInfo & mosaic,
        RGBLinearize & demosaic);

    Part partOf(int32_t index) const
    {
        const int32_t in_row = Region(photo).getBlocks(tile).x;
        const Region first(index % in_row * tile.x, index / in_row * tile.y);
        return {first, Region(std::min(tile.x, photo.x - first.x), std::min(tile.y, photo.y - first.y))};
    }

    template <typename... Outputs>
    void store(const char * kernel, const Part & part, Outputs &... outputs)
    {
        const Scale & scale = images->scales[0];
        run(kernel, part.size, *images->colours, *scale.input, *scale.clean, *images->blurred, *scale.variance, *images->mean,
            *images->grain[0], *images->grain[1], *images->grain[2], *images->grain[3], *images->smooth[1], *images->kept, outputs...,
            *images->noise, *images->settings, MARGIN, part.first.x, part.first.y, part.size.x, part.size.y);
    }

    void finishCoarseColours()
    {
        if (values.colour <= 0.0f)
            return;
        const napalm::Img * input = images->small_colours.get();
        for (int32_t level = FINE_LEVELS; level < LEVELS; ++level)
        {
            const int32_t index = level - FINE_LEVELS;
            napalm::Img & smooth = *images->small_smooth[index % 2];
            colourLevel(level, 1 << index, *input, smooth, *images->small_mean, *images->small_taken, *images->small_kept);
            input = &smooth;
        }
        run("detail_colour_change", input->img_size, *images->small_colours, *input, *images->small_kept, *images->small_change);
    }

    std::array<float, 3> scales() const { return highlights ? clipped_photo.scales() : std::array{1.0f, 1.0f, 1.0f}; }

    void setLargest(float brightest)
    {
        largest = 1.25f * std::sqrt(brightest + noise.brightness_offset);
        const auto & grain = values.grain;
        images->settings = buffer({values.brightness, values.colour, values.sharpening, values.sharpening_halo, values.sharpening_mask,
            values.sharpening_floor, largest, 1.0f / values.brightness_strength, grain[0], grain[1] - grain[0], grain[2] - grain[1],
            grain[3] - grain[2], grain[4] - grain[3]});
    }

    napalm::Context & ctx;
    napalm::gen::detail steps;
    napalm::gen::detail_dct blocks;
    Strips strips;
    std::optional<Images> images;
    Region photo;
    Region tile;
    DetailNoise noise;
    DetailValues values;
    float largest = 1.0f;
    Highlights * highlights = nullptr;
    Highlights::Photo clipped_photo;
};

Detail::Detail(napalm::Context & ctx) : m_private(std::make_unique<Private>(ctx)) {}

Detail::~Detail() = default;

void Detail::start(Region photo_size, int32_t tile_size, const DetailNoise & noise, const DetailValues & values)
{
    Private & p = *m_private;
    const auto side = [&](int32_t length) { return std::min(tile_size, (length + ALIGNMENT - 1) / ALIGNMENT * ALIGNMENT); };
    const Region tile(side(photo_size.x), side(photo_size.y));
    if (!p.images || p.photo != photo_size || p.tile != tile)
    {
        p.images.reset();
        Private::Images images;
        const Region full(tile.x + 2 * MARGIN, tile.y + 2 * MARGIN);
        const auto R = napalm::IMG_CHANNEL_FORMAT_R;
        const auto RG = napalm::IMG_CHANNEL_FORMAT_RG;
        const auto RGBA = napalm::IMG_CHANNEL_FORMAT_RGBA;
        images.mosaic = p.image(R, full);
        for (Image * image : {&images.colours, &images.mean, &images.smooth[0], &images.smooth[1]})
            *image = p.image(RGBA, full);
        images.taken = p.image(RG, full);
        images.blurred = p.image(R, full);
        images.work = p.image(R, full);
        for (Image & image : images.grain)
            image = p.image(R, full);
        for (size_t i = 0; i < images.scales.size(); ++i)
            for (Image * image : {&images.scales[i].input, &images.scales[i].variance, &images.scales[i].pilot,
                     &images.scales[i].clean, &images.scales[i].work})
                *image = p.image(R, Region(full.x >> i, full.y >> i));
        images.kept.reset(p.ctx.createBuffer(size_t(full.x) * full.y * 2 * sizeof(float)));
        const Region small = photo_size.getBlocks(SMALL, SMALL);
        for (Image * image : {&images.small_colours, &images.small_mean, &images.small_smooth[0], &images.small_smooth[1]})
            *image = p.image(RGBA, small);
        images.small_taken = p.image(RG, small);
        images.small_change = p.image(RG, small);
        images.small_kept.reset(p.ctx.createBuffer(size_t(small.x) * small.y * 2 * sizeof(float)));
        const size_t blocks = size_t(full.x / 2 - BLOCK_EDGES[0] + 3) * (full.y / 2 - BLOCK_EDGES[0] + 3);
        images.squares.reset(p.ctx.createBuffer(blocks * 64 * sizeof(float)));
        images.block_weights.reset(p.ctx.createBuffer(blocks * sizeof(float)));
        images.weights = p.buffer(blurWeights());
        p.images = std::move(images);
        p.photo = photo_size;
        p.tile = tile;
    }
    p.noise = noise;
    p.values = values;
    p.images->fringes = p.buffer({values.fringes.begin(), values.fringes.end()});
    p.images->fringes_left = p.buffer(values.moves_colours ? std::vector<float>(values.fringes.size(), 0.0f) :
        std::vector<float>(values.fringes.begin(), values.fringes.end()));

    std::vector<float> model(noise.multipliers.begin(), noise.multipliers.end());
    model.push_back(noise.brightness_offset);
    for (const auto & channel : noise.bands)
        for (const auto & band : channel)
            model.insert(model.end(), band.begin(), band.end());
    const auto addSum = [&](const auto & channel, size_t first_band) {
        constexpr std::array<float, 3> REST{0.75f, 0.19f, 0.06f}; /// the last band is shared by three levels
        for (size_t i = 0; i < 4; ++i)
        {
            float sum = 0.0f;
            for (size_t band = first_band; band < channel.size() + 2; ++band)
                sum += band + 1 < channel.size() ? channel[band][i] : REST[band + 1 - channel.size()] * channel.back()[i];
            model.push_back(sum);
        }
    };
    addSum(noise.bands[0], 0);
    for (size_t level = 0; level < LEVELS; ++level)
        for (const size_t channel : {1, 2})
            addSum(noise.bands[channel], level);
    p.images->noise = p.buffer(model);

    std::vector<float> tables;
    for (const DetailNoise::Coefficients & coefficients : noise.coefficients)
    {
        for (const bool weighted : {false, true})
            for (int row = 0; row < 8; ++row)
                for (int column = 0; column < 8; ++column)
                {
                    const float weight = 1.0f + values.fine_weight * float(std::max(std::max(row, column) - 3, 0));
                    tables.push_back(coefficients[column * 8 + row] * (weighted ? weight : 1.0f));
                }
    }
    p.images->blocks = p.buffer(tables);

    p.highlights = nullptr;
    p.setLargest((noise.multipliers[0] + 2.0f * noise.multipliers[1] + noise.multipliers[2]) / 4.0f);
}

void Detail::repairHighlights(Highlights & highlights, const Highlights::Photo & photo)
{
    m_private->highlights = &highlights;
    m_private->clipped_photo = photo;
    m_private->setLargest(photo.brightest * std::ranges::max(m_private->noise.multipliers));
}

int32_t Detail::tileCount() const
{
    return m_private->photo.getBlocks(m_private->tile).area();
}

void Detail::Private::demosaicPart(Region first, const napalm::Img & linear, float black, float white, const color::MosaicInfo & mosaic,
    RGBLinearize & demosaic)
{
    const Region full = images->colours->img_size;
    const bool is_xtrans = mosaic.pattern == color::MosaicInfo::PATTERN_XTRANS;
    if (mosaic.pattern == color::MosaicInfo::PATTERN_LINEAR)
        return demosaic.copyColours(linear, *images->colours, Region(first.x - MARGIN, first.y - MARGIN));

    if (highlights)
        highlights->repair(clipped_photo, *images->mosaic, Region(first.x - MARGIN, first.y - MARGIN),
            {noise.scale, noise.offset, is_xtrans ? 0.0f : values.hot_pixel_limit});
    else if (is_xtrans)
        run("detail_part_of_xtrans", full, linear, *images->mosaic, black, white, first.x - MARGIN, first.y - MARGIN, photo.x, photo.y);
    else
        run("detail_repair", full, linear, *images->mosaic, black, white, first.x - MARGIN, first.y - MARGIN, photo.x, photo.y,
            noise.scale, noise.offset, values.hot_pixel_limit);
    if (values.moves_colours && !is_xtrans)
    {
        run("detail_move_colours", full, *images->mosaic, *images->work, *images->fringes,
            int32_t(color::startingAt(mosaic, first.x - MARGIN, first.y - MARGIN).pattern), first.x - MARGIN, first.y - MARGIN);
        std::swap(images->mosaic, images->work);
    }
    const float strongest = std::ranges::max(noise.multipliers);
    const float brightest = highlights ? clipped_photo.brightest : 1.0f;
    DemosaicSettings settings{.brightest = -NOTHING, .lowest = NOTHING, .highest = -NOTHING, .noise_scale = noise.scale, .noise_offset = noise.offset,
        .curve = noise.demosaic_curve};
    std::ranges::transform(noise.multipliers, settings.multipliers.begin(), [&](float value) { return value / (strongest * brightest); });
    demosaic.demosaic(images->mosaic.get(), images->colours.get(), color::startingAt(mosaic, first.x - MARGIN, first.y - MARGIN), settings);
}

void Detail::Private::calculateTile(const Part & part, const napalm::Img & linear, float black, float white, const color::MosaicInfo & mosaic,
    RGBLinearize & demosaic)
{
    const Region full = images->colours->img_size;
    const auto & [first, size] = part;
    demosaicPart(first, linear, black, white, mosaic, demosaic);

    blur(*images->colours, *images->smooth[0], *images->smooth[1], MEAN, MEAN_RADIUS, 1);
    run("detail_local_mean", full, *images->smooth[1], *images->mean, *images->noise);
    Scale & scale = images->scales[0];
    run("detail_brightness", full, *images->colours, *images->mean, *scale.input, *scale.variance, *images->noise,
        values.brightness_strength, values.speck_limit);
    cleanBrightness();

    run("detail_colour_start", full, *images->colours, *scale.clean, *images->mean, *scale.variance, *images->smooth[0], *images->noise,
        values.brightness / values.brightness_strength);
    if (values.colour > 0.0f)
    {
        for (int32_t level = 0; level < FINE_LEVELS; ++level)
            colourLevel(level, 1 << level, *images->smooth[level % 2], *images->smooth[1 - level % 2], *images->mean, *images->taken, *images->kept,
                colourEdge(level), KEPT_EDGE);
        const Region small = Region(size).getBlocks(SMALL, SMALL);
        for (const auto & [from, to] : {std::pair(&images->smooth[1], &images->small_colours), std::pair(&images->mean, &images->small_mean)})
            run("detail_colour_small", small, **from, **to, MARGIN, first.x / SMALL, first.y / SMALL, small.x, small.y);
        if (mosaic.pattern != color::MosaicInfo::PATTERN_LINEAR)
        {
            run("detail_clean_colours", full, *scale.clean, *images->smooth[1], *images->kept, *images->smooth[0], *images->noise,
                KEPT_EDGE);
            run("detail_edges", full, *images->smooth[0], *images->taken, *images->noise, *images->fringes_left, first.x - MARGIN, first.y - MARGIN,
                MARGIN - EDGE_REACH);
            run("detail_edges_clean", full, *images->taken, *images->smooth[0], *images->kept, *images->noise, MARGIN);
        }
    }

    blur(*scale.clean, *images->work, *images->blurred, GAUSS, BLUR_RADIUS, 1, MARGIN - 1);
    const auto edge_of = [&](size_t level) { return MARGIN - ((2 << images->grain.size()) - (2 << level)); };
    run("detail_removed", full, *scale.input, *scale.clean, *scale.pilot, edge_of(0));
    for (size_t level = 0; level < images->grain.size(); ++level)
        blur(level == 0 ? *scale.pilot : *images->grain[level - 1], *images->work, *images->grain[level], WAVELET, 2, 1 << level, edge_of(level + 1));
}

void Detail::processTile(int32_t tile, const napalm::Img & linear, float black, float white, const color::MosaicInfo & mosaic, RGBLinearize & demosaic,
    napalm::Img & output)
{
    const Private::Part part = m_private->partOf(tile);
    m_private->calculateTile(part, linear, black, white, mosaic, demosaic);
    m_private->store("detail_store", part, output);
}

void Detail::processTile(int32_t tile, const napalm::Img & linear, float black, float white, const color::MosaicInfo & mosaic, RGBLinearize & demosaic,
    Kept & kept)
{
    Private & p = *m_private;
    const Private::Part part = p.partOf(tile);
    p.calculateTile(part, linear, black, white, mosaic, demosaic);
    p.store("detail_keep", part, *kept.parts, *kept.colours);
    const Region size(part.size.x + 2 * BLUR_RADIUS, part.size.y + 2 * BLUR_RADIUS);
    p.run("detail_keep_brightness", size, *p.images->scales[0].clean, *kept.brightness, MARGIN - BLUR_RADIUS, part.first.x, part.first.y,
        size.x, size.y);
}

void Detail::finish(napalm::Img & output, float black)
{
    Private & p = *m_private;
    p.finishCoarseColours();
    const auto scales = p.scales();
    p.strips.change(output, [&](const napalm::Img & strip, Region size, int32_t first_row) {
        p.run("detail_finish", size, strip, output, first_row, *p.images->small_change, *p.images->noise, p.largest, p.values.colour,
            scales[0], scales[1], scales[2], black);
    });
}

Detail::Kept Detail::reserveKept() const
{
    const Private & p = *m_private;
    Kept kept;
    kept.brightness = p.image(napalm::IMG_CHANNEL_FORMAT_R, Region(p.photo.x + 2 * BLUR_RADIUS, p.photo.y + 2 * BLUR_RADIUS));
    kept.parts = p.image(napalm::IMG_CHANNEL_FORMAT_RG, p.photo);
    kept.colours.reset(p.ctx.createImg(napalm::ImgFormat(napalm::IMG_CHANNEL_FORMAT_RGBA, napalm::DATA_TYPE_UNORM_INT16), p.photo));
    return kept;
}

void Detail::finish(Kept & kept)
{
    Private & p = *m_private;
    p.finishCoarseColours();
    p.ctx.finish(0);
    kept.colour_change = std::move(p.images->small_change);
    kept.noise = std::move(p.images->noise);
    kept.weights = std::move(p.images->weights);
    kept.scales = p.scales();
    kept.largest = p.largest;
    kept.colour = p.values.colour;
    kept.halo = p.values.sharpening_halo;
    releaseMemory();
}

void Detail::sharpen(const Kept & kept, float sharpening, napalm::Img & output, float black)
{
    Private & p = *m_private;
    const napalm::ImgFormat format(napalm::IMG_CHANNEL_FORMAT_R, output.format.data_type);
    p.strips.forEach(output.img_size, format, [&](const napalm::Img & strip, Region size, int32_t first_row) {
        p.run("detail_sharpen", size, *kept.brightness, *kept.parts, strip, first_row, *kept.weights, GAUSS, sharpening, kept.halo, kept.largest);
        p.run("detail_finish_sharpened", size, strip, *kept.colours, output, first_row, *kept.colour_change, *kept.noise, kept.largest,
            kept.colour, kept.scales[0], kept.scales[1], kept.scales[2], black);
    });
}

void Detail::releaseMemory()
{
    m_private->images.reset();
}
}
