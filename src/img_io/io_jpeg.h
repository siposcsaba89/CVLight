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
                       napalm::Img & img,
                       const ExifInfo & info = ExifInfo()) override;
    virtual void write(const std::string & fname,
                       const HostImage & img,
                       const ExifInfo & info = ExifInfo()) override;

private:
    std::vector<uint8_t> m_data;
    std::vector<uint16_t> m_tmp; // if data need to be convertet to uint8

};

}