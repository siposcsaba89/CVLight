#pragma once

#include <cstdint>
#include <memory>
#include <span>
#include <napalm/napalm.h>

namespace cvl
{
    /// Repairs small round spots with an area beside them.
    class Retouch
    {
    public:
        struct Spot
        {
            float x = 0.0f; /// in pixels, the middle of the first one is at 0.5
            float y = 0.0f;
            float radius = 0.0f;
            int32_t across = 0; /// from a pixel of the spot to its source
            int32_t down = 0;

            bool operator==(const Spot &) const = default;
        };
        struct Box
        {
            int32_t left = 0;
            int32_t top = 0;
            int32_t width = 0;
            int32_t height = 0;
        };

        explicit Retouch(napalm::Context & ctx);
        ~Retouch();
        Retouch(const Retouch &) = delete;
        Retouch & operator=(const Retouch &) = delete;

        /// Around the centre. Pixels up to here change, because the spot has a soft edge.
        static float reach(float radius);
        /// Pixels up to here are compared with those of the source.
        static float border(float radius);
        static Box changedBox(const Spot & spot, const napalm::ImgRegion & photo);
        static size_t savedSize(const Box & box);

        /// The photo has four channels with 16 bits.
        void save(const napalm::Img & photo, const Box & box, napalm::Buffer & saved);
        void restore(napalm::Img & photo, const Box & box, const napalm::Buffer & saved);
        /// One after the other. A spot that comes later is not used for the border of the ones before. Black is what the photo
        /// stores for black.
        void repair(napalm::Img & photo, std::span<const Spot> spots, float black);
    private:
        class Private;
        std::unique_ptr<Private> m_private;
    };
}
