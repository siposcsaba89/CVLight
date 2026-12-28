#pragma once

#include <array>
#include <cstdint>
#include <memory>
#include <napalm/napalm.h>

namespace cvl
{
    /// The smooth brightness of the area around each place of a photo, for highlights and shadows. HSVCorrection reads it.
    class LightBase
    {
    public:
        explicit LightBase(napalm::Context & ctx);
        ~LightBase();
        LightBase(const LightBase &) = delete;
        LightBase & operator=(const LightBase &) = delete;

        /// How many pixels of the photo one cell of the result is wide and high.
        static int32_t cellSize(const napalm::ImgRegion & photo);
        /// The first half of the work, which does not depend on the exposure. The scales make white 1 in each channel of the
        /// photo. Brighter values are clipped to the limit. Black is what the photo stores for black.
        std::unique_ptr<napalm::Img> measure(const napalm::Img & photo, const std::array<float, 3> & scales, float limit, float black);
        /// The exposure is the factor by which the photo will be brighter. The same scene gets the same areas with any exposure.
        std::unique_ptr<napalm::Img> calculate(const napalm::Img & measured, float exposure);
        /// Shares of the channels in the brightness.
        static constexpr std::array<float, 3> WEIGHTS{0.25f, 0.5f, 0.25f};
    private:
        class Private;
        std::unique_ptr<Private> m_private;
    };
}
