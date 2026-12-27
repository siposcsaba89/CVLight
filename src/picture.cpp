#include "CVLight/picture.h"
#include <array>
#include <napalm/gen/programs/picture.h>

namespace cvl
{
    namespace
    {
        using ImgPtr = std::unique_ptr<napalm::Img>;

        enum Parts
        {
            HAS_HUE_SAT_MAP = 1,
            HAS_LOOK_TABLE = 2,
            HAS_LOOK = 4,
            HAS_USER_CURVE = 8,
            HAS_LIGHT = 16,
            KEEPS_HUE = 32
        };

        ImgPtr emptyImage(napalm::Context & ctx, napalm::ImgChannelFormat channels, napalm::ImageType type)
        {
            const std::array<float, 4> zeros{};
            ImgPtr image(ctx.createImg(napalm::ImgFormat(channels, napalm::DATA_TYPE_FLOAT, type), napalm::ImgRegion(1, 1, 1)));
            image->write(zeros.data());
            return image;
        }
    }

    /// A kernel needs all images and buffers, also those that it does not read.
    struct Picture::Private
    {
        explicit Private(napalm::Context & ctx) :
            program(*napalm::ProgramStore::create(&ctx)),
            no_curve(emptyImage(ctx, napalm::IMG_CHANNEL_FORMAT_R, napalm::IMAGE_TYPE_IMAGE1D)),
            no_image(emptyImage(ctx, napalm::IMG_CHANNEL_FORMAT_RGBA, napalm::IMAGE_TYPE_IMAGE2D)),
            no_table(emptyImage(ctx, napalm::IMG_CHANNEL_FORMAT_RGBA, napalm::IMAGE_TYPE_IMAGE3D)),
            no_numbers(ctx.createBuffer(32 * sizeof(float), napalm::MEM_FLAG_READ_ONLY))
        {
            const std::array<float, 32> zeros{};
            no_numbers->write(zeros.data());
        }
        napalm::gen::picture program;
        ImgPtr no_curve, no_image, no_table;
        std::unique_ptr<napalm::Buffer> no_numbers;
    };

    Picture::Picture(napalm::Context & ctx) : m_private(std::make_unique<Private>(ctx))
    {
    }

    Picture::~Picture() = default;

    void Picture::operator()(const Input & input, napalm::Img & target)
    {
        const auto given = [](const auto * wanted, const auto & other) { return wanted ? wanted : other.get(); };
        const int32_t parts = (input.hue_sat_map ? HAS_HUE_SAT_MAP : 0) | (input.look_table ? HAS_LOOK_TABLE : 0) |
            (input.look_stage ? HAS_LOOK : 0) | (input.user_curve ? HAS_USER_CURVE : 0) | (input.light ? HAS_LIGHT : 0) |
            (input.keeps_hue ? KEEPS_HUE : 0);
        const napalm::ImgRegion block(16, 16);
        m_private->program("picture_kernel")(0, napalm::ImgRegion(input.size).getBlocks(block), block, input.photo, target,
            input.camera_to_pro_photo, input.camera_white, input.output_to_photo, given(input.light_base, m_private->no_image),
            given(input.base, m_private->no_numbers), given(input.hue_sat_map, m_private->no_table),
            given(input.look_table, m_private->no_table), input.curve, given(input.look_stage, m_private->no_numbers),
            given(input.user_curve, m_private->no_curve), input.pro_photo_to_output, given(input.light, m_private->no_numbers), parts,
            input.first_row, input.size.x, input.size.y, input.headroom, input.white, input.black, input.exposure);
    }
}
