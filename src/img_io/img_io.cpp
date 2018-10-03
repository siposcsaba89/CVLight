#include "..\..\include\CVLight\img_io.h"
#include "CVLight/img_io.h"
#include "io_jpeg.h"

namespace cvl
{

std::unique_ptr<ImgWriter> cvl::ImgWriter::create(napalm::Context & ctx,
    EncoderType img_io_type)
{
    switch (img_io_type)
    {
    case cvl::ENCODER_TYPE_JPEG:
        return std::unique_ptr<ImgWriter>(new JpegEncoder(ctx));
        break;
    default:
        break;
    }
    return nullptr;
}

ImgWriter::~ImgWriter()
{
}

}
