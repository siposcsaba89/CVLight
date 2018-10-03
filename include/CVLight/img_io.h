#pragma once
#include <CVLight/raw.h>
#include <napalm/napalm.h>
#include <CVLight/cv_light.h>
#include <memory>
namespace cvl
{

enum EncoderType : uint16_t
{
    ENCODER_TYPE_JPEG
};

class ImgWriter
{
public:
    static std::unique_ptr<ImgWriter> create(napalm::Context & ctx, 
        EncoderType img_io_type = ENCODER_TYPE_JPEG);
public:
    virtual ~ImgWriter();
    virtual void write(const std::string & fname,
                       napalm::Img & img,
                       const ExifInfo & info = ExifInfo()) = 0;
    virtual void write(const std::string & fname,
                       const HostImage & img,
                       const ExifInfo & info = ExifInfo()) = 0;
};


void saveImg(
    const std::string & fname,
    const napalm::Img & img,
    const ExifInfo & info = ExifInfo());
}
