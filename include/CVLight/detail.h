#pragma once

#include <array>
#include <cstdint>
#include <memory>
#include <napalm/napalm.h>
#include <color/sensor.h>
#include "CVLight/highlights.h"
#include "CVLight/rgb_linearize.h"

namespace cvl
{
    /// The noise of a photo, for values from black to white as 0 to 1. The variance of a raw value x is scale * x + offset.
    struct DetailNoise
    {
        static constexpr size_t CHANNELS = 3; /// brightness, red - green, blue - green
        static constexpr size_t BANDS = 6; /// five levels of the wavelet and the rest
        static constexpr size_t SCALES = 3; /// each half as large as the one before
        using Coefficients = std::array<float, 64>;

        float scale = 0.0f;
        float offset = 0.0f;
        std::array<float, 3> multipliers{1.0f, 1.0f, 1.0f}; /// as shot, green is 1
        float demosaic_curve = 0.0f; /// see DemosaicSettings, the bands must be measured with it
        float brightness_offset = 0.0f; /// added before the square root
        /// After the demosaic the variance of a band is the product with (red, green, blue, 1).
        std::array<std::array<std::array<float, 4>, BANDS>, CHANNELS> bands{};
        /// The variance of the coefficients of a block of flat noise, relative to that of the brightness. The first index is
        /// the horizontal frequency.
        std::array<Coefficients, SCALES> coefficients{};
    };

    struct DetailValues
    {
        float brightness = 1.0f; /// 0 to 1: share of the filtered brightness
        float brightness_strength = 1.0f; /// factor for the variance of the noise
        float colour = 1.0f;
        float colour_strength = 1.0f;
        float sharpening = 1.0f;

        float hot_pixel_limit = 4.0f; /// in standard deviations
        float speck_limit = 2.0f;
        float threshold = 3.0f;
        float second_pass = 1.0f;
        float fine_weight = 0.5f; /// the limit grows by this for each frequency above 3
        std::array<float, 5> grain{}; /// share of the removed noise that comes back, from fine to coarse
        float colour_range_brightness = 1.5f; /// in standard deviations
        float colour_range = 4.0f;
        std::array<float, 7> colour_limits{};
        float sharpening_mask = 0.15f; /// in standard deviations
        float sharpening_floor = 0.0008f;
        float sharpening_halo = 0.12f; /// share of the range of the neighbours
        /// By how much the lens moves red and blue, in pixels of the photo: centre x and y, 1 / unit, 7 terms of red, x and y by which all
        /// of red is moved, the same for blue.
        std::array<float, 21> fringes{};
        bool moves_colours = false; /// red and blue of a Bayer pattern move back before the demosaic, so that the photo has no fringes
    };

    /// Reduces noise and sharpens between the linear raw image and the demosaiced photo. The photo is divided into tiles, so
    /// that other work can run between them. After the last tile, finish() makes the picture.
    class Detail
    {
    public:
        /// What sharpen() needs of a photo, 20 bytes for each pixel.
        struct Kept
        {
            static constexpr size_t BYTES = 20;

            std::unique_ptr<napalm::Img> brightness; /// clean, with an edge around the photo
            std::unique_ptr<napalm::Img> parts; /// the share of the sharpening and the brightness it is added to
            std::unique_ptr<napalm::Img> colours; /// the last channel is 1, or from Highlights::markBlown()
            std::unique_ptr<napalm::Img> colour_change;
            std::unique_ptr<napalm::Buffer> noise, weights;
            std::array<float, 3> scales{1.0f, 1.0f, 1.0f};
            float largest = 1.0f;
            float colour = 0.0f;
            float halo = 0.0f;
        };

        explicit Detail(napalm::Context & ctx);
        ~Detail();
        Detail(const Detail &) = delete;
        Detail & operator=(const Detail &) = delete;

        /// Reserves the memory for tiles of this size, a multiple of 32, and for a photo of this size.
        void start(napalm::ImgRegion photo_size, int32_t tile_size, const DetailNoise & noise, const DetailValues & values);
        /// Before the first tile. The finished colours are then multiplied by its scales(). It must stay until finish().
        void repairHighlights(Highlights & highlights, const Highlights::Photo & photo);
        int32_t tileCount() const;
        /// The output has 16 bits and four channels. Until finish() it holds other values than colours. Black is what it stores for
        /// black then. A photo without a mosaic has black 0 and white 1.
        void processTile(int32_t tile, const napalm::Img & linear, float black, float white, const color::MosaicInfo & mosaic,
            RGBLinearize & demosaic, napalm::Img & output);
        void finish(napalm::Img & output, float black);

        /// Instead of a picture, the same work can give what every sharpening starts from. It can be used again for a photo of the
        /// same size.
        Kept reserveKept() const;
        void processTile(int32_t tile, const napalm::Img & linear, float black, float white, const color::MosaicInfo & mosaic,
            RGBLinearize & demosaic, Kept & kept);
        /// Ends the work and releases the memory.
        void finish(Kept & kept);
        /// Makes the picture that the whole work would make with this sharpening, bit for bit.
        void sharpen(const Kept & kept, float sharpening, napalm::Img & output, float black);
        void releaseMemory();
    private:
        class Private;
        std::unique_ptr<Private> m_private;
    };
}
