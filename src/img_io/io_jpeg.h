#pragma once
#include "CVLight/img_io.h"

namespace cvl
{

class JpegEncoder : public ImgWriter
{
public:
    JpegEncoder();
    virtual ~JpegEncoder();
    virtual void write(const std::string & fname,
                       const napalm::Img & img,
                       const ExifInfo & info = ExifInfo());
    virtual void write(const std::string & fname,
                       const HostImage & img,
                       const ExifInfo & info = ExifInfo());

private:
};

}