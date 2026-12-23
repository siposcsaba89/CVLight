#include "CVLight/convert.h"
#include "napalm/gen/programs/kernel_convert.h"

namespace cvl
{

struct Convert::Private
{
    Private(napalm::Context * context) : ctx(context), 
        convert_kernel(*napalm::ProgramStore::create(ctx))
    {

    }
    napalm::Context * ctx = nullptr;
    napalm::gen::kernel_convert convert_kernel;
};

Convert::Convert(napalm::Context & ctx)
{
    m_private.reset(new Private(&ctx));
}
void Convert::convertToBuffer(const napalm::Img & img, napalm::Buffer & buffer, ConvertTo convert_to)
{
    const char * kernel = nullptr;
    float element_scale = 255.0f;
    int32_t pixel_size = 0;
    switch (convert_to)
    {
    case cvl::CONVERT_IMG_TO_BUFFER_RGB8:
        kernel = "img_to_buff_rgb8";
        pixel_size = 3;
        break;
    case cvl::CONVERT_IMG_TO_BUFFER_RGBA8:
        kernel = "img_to_buff_rgba8";
        pixel_size = 4;
        break;
    case cvl::CONVERT_IMG_TO_BUFFER_RGB16:
        kernel = "img_to_buff_rgb16";
        pixel_size = 6;
        element_scale = 65535.0f;
        break;
    default:
        throw napalm::Error("this conversion of an image is not implemented");
    }
    int32_t w = img.img_size.x;
    int32_t h = img.img_size.y;
    if (buffer.buff_size < size_t(w) * h * pixel_size)
        throw napalm::Error("the buffer is too small for the converted image");

    auto block_size = napalm::ImgRegion(16, 16);
    auto block_num = napalm::ImgRegion(w, h).getBlocks(block_size);
    m_private->convert_kernel(kernel)(0, block_num, block_size, img, buffer, element_scale, w, h);
}
Convert::~Convert()
{
}
}
