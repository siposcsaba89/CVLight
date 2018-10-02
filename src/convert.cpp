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
    switch (convert_to)
    {
    case cvl::CONVERT_IMG_TO_BUFFER_RGB8:
    {
        int32_t w = img.img_size.x;
        int32_t h = img.img_size.y;
        int32_t d = img.img_size.z;
        
        auto block_size = napalm::ImgRegion(16, 16);
        auto block_num = napalm::ImgRegion(w, h, d).getBlocks(block_size);



        float element_scale = 255.0f;
        //if (img.format.data_type == napalm::DATA_TYPE_UNSIGNED_INT16)
            //element_scale = 255 / 65535;

        m_private->convert_kernel("img_to_buff_rgb8")(0, block_num, block_size,img,buffer, 
                                                      element_scale, w, h);
    }
        break;
    case cvl::CONVERT_IMG_TO_BUFFER_RGBA8:
        break;
    case cvl::CONVERT_IMG_TO_BUFFER_GRAY8:
        break;
    case cvl::CONVERT_IMG_TO_BUFFER_RGB16:
        break;
    case cvl::CONVERT_IMG_TO_BUFFER_RGBA16:
        break;
    case cvl::CONVERT_IMG_TO_BUFFER_GRAY16:
        break;
    case cvl::CONVERT_TO_GRAY8:
        break;
    default:
        break;
    }
}
Convert::~Convert()
{
}
}
