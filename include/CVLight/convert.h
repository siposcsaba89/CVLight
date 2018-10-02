#pragma once
#include <memory>
#include <napalm/napalm.h>

namespace cvl
{

enum ConvertTo
{
    CONVERT_IMG_TO_BUFFER_RGB8,
    CONVERT_IMG_TO_BUFFER_RGBA8,
    CONVERT_IMG_TO_BUFFER_GRAY8,
    CONVERT_IMG_TO_BUFFER_RGB16,
    CONVERT_IMG_TO_BUFFER_RGBA16,
    CONVERT_IMG_TO_BUFFER_GRAY16,
    CONVERT_TO_GRAY8,
};

class Convert
{
public:
    Convert(napalm::Context & ctx);
    void convertToBuffer(const napalm::Img & img, napalm::Buffer & buffer, ConvertTo);
    ~Convert();
private:
    struct Private;
    std::unique_ptr<Private> m_private;
};
}