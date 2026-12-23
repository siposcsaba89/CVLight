#pragma once
#include <vector>
#include <inttypes.h>
#include <fstream>
#include <memory>
#include <CVLight/cv_light.h>
#include <color/profile.h>
#include <opencv2/opencv.hpp>
class dng_negative;
class dng_file_stream;
class dng_host;
class dng_info;

namespace rawdecode
{
class RawFile;
}

namespace rl
{
 
    enum RawFileLoaderStatus
    {
        STATUS_OK = 0,
        STATUS_FAILED_TO_OPEN = 1,
        STATUS_BAD_FORMAT = 2,
    };

    enum ByteOrder : int32_t
    {
        BYTE_ORDER_LITTLE_ENDIAN = 18761,
        BYTE_ORDER_BIG_ENDIAN = 0
    };

    struct RawImage
    {
        void setCameraNeutral(const Eigen::Vector3f & cam_neutral);

        color::MosaicInfo mosaic_info;
        cvl::ExifInfo exif_info;
        const uint8_t * img_data = nullptr;
        color::Rect2i bounds;

        std::vector<color::CameraProfile> camera_profiles;
        bool approximate_profile = false; /// the file contains no complete colour profile

        Eigen::Vector3f camera_neutral;
        bool has_cam_neutral = false;

        float stage3_gain;
        float shadow_scale;

        color::LinearizationInfo linearization_info;
        std::string fname;
    };

    class RawFileLoader
    {
    public:
        RawFileLoader();
        void parse(const std::string & raw_file);
        void readPreview(cv::Mat & preview_image, int preferred_width);
        void getPreviewSize(int & w, int & h, int preferred_width);
        const RawImage & open(napalm::Context * ctx);
        void close();
        void readExif(cvl::ExifInfo & exif_info);
        void readRaw(char * data); /// memory must be allocated, data size can be found in ExifInfo
        void readJpeg(char * data); /// memory must be allocated, data size can be found in ExifInfo
        void readRaw(std::vector<uint8_t> & data);
        void readJpeg(std::vector<uint8_t> & data);
        const RawImage & getRawImage() const;
        ~RawFileLoader();
        /// status of the last parse()/open() call
        RawFileLoaderStatus status() const { return m_status != STATUS_OK ? m_status : m_open_status; }
    private:
        bool parseNative(const std::string & raw_file);
        RawFileLoaderStatus openNative();
        void parseImpl(const std::string & raw_file);
        RawFileLoaderStatus openImpl(napalm::Context * ctx);
        bool ready() const;
        RawFileLoaderStatus m_status = STATUS_OK; /// result of parse()
        RawFileLoaderStatus m_open_status = STATUS_OK; /// result of open()
        bool m_sdk_ref = false; /// this instance holds a reference on the global xmp sdk
        std::vector<uint8_t> m_raw_buffer; /// tightly packed copy of the raw data (if needed)
        std::unique_ptr<rawdecode::RawFile> m_native; /// set for files rawdecode can read, the dng members are unused then
        std::unique_ptr<dng_negative> m_dng_negative;
        std::unique_ptr<dng_file_stream> m_dng_stream;
        std::unique_ptr<dng_host> m_dng_host;
        std::unique_ptr<dng_info> m_dng_info;
        RawImage m_raw_image;
    };
}