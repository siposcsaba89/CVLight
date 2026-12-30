#pragma once

#include <array>
#include <cstdint>
#include <memory>
#include <vector>
#include <napalm/napalm.h>
#include <color/sensor.h>
#include "CVLight/rgb_linearize.h"

namespace cvl
{
    /// Rebuilds clipped values of the linear raw image from the channels that are not clipped and from the colours around.
    /// Where all channels are clipped, the result is neutral.
    class Highlights
    {
    public:
        /// For cells of 16 x 16 pixels, row after row.
        struct Areas
        {
            std::unique_ptr<napalm::Buffer> colours; /// of bright areas
            std::unique_ptr<napalm::Buffer> clipped; /// 1 where the cell or one beside it has a clipped pixel, null without any
            std::vector<bool> clipped_rows; /// of cells
        };
        struct Photo
        {
            const napalm::Img * linear = nullptr;
            color::MosaicInfo mosaic;
            float black = 0.0f; /// value of black in the linear image, 1 is where the sensor clips
            float brightest = 1.0f; /// where the sensor clips, from black as 0 to white as 1
            std::array<float, 3> multipliers{1.0f, 1.0f, 1.0f}; /// make white neutral, the largest is 1
            const Areas * areas = nullptr; /// from findAreas()
            float noise_scale = 0.0f; /// see DemosaicSettings
            float noise_offset = 0.0f;
            float curve = 0.0f;

            /// Multiplied by them, the brightest rebuilt colours are 1.
            std::array<float, 3> scales() const;
        };
        struct HotPixels
        {
            float noise_scale = 0.0f;
            float noise_offset = 0.0f;
            float limit = 0.0f; /// in standard deviations, 0 changes nothing. Must be 0 for X-Trans
        };

        explicit Highlights(napalm::Context & ctx);
        ~Highlights();
        Highlights(const Highlights &) = delete;
        Highlights & operator=(const Highlights &) = delete;

        Areas findAreas(const Photo & photo);
        /// Black is 0 and white 1 in the output. Brighter values reach up to 1 / scale. The output can be a part of
        /// the photo, places outside of the photo are mirrored, or repeated for X-Trans.
        void repair(const Photo & photo, napalm::Img & output, napalm::ImgRegion first, const HotPixels & hot_pixels);
        /// The colours of the demosaiced photo are multiplied by the scales.
        void demosaic(const Photo & photo, napalm::Img & output, RGBLinearize & demosaic, float output_black);
        /// The last channel of the demosaiced photo must be 1. It becomes less where part of a pixel has no colour because every
        /// channel was clipped.
        void markBlown(const Photo & photo, napalm::Img & demosaiced);
    private:
        class Private;
        std::unique_ptr<Private> m_private;
    };
}
