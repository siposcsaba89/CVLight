#pragma once

#include <array>
#include <memory>
#include <napalm/napalm.h>
#include <color/sensor.h>


namespace cvl
{
    struct DemosaicSettings
    {
        float black = 0.0f; /// value of black in the input
        float white = 1.0f; /// value of white in the input
        float brightest = 1.0f; /// larger values of the input are cut
        std::array<float, 3> multipliers{1.0f, 1.0f, 1.0f}; /// for neutral colours during the demosaic, at most 1
        float lowest = 0.0f; /// the output is cut here and at the highest value
        float highest = 1.0f;
        float output_black = 0.0f; /// value of black in the output, white is 1
        /// The variance of a value x of the input, from black to white as 0 to 1, is noise_scale * x + noise_offset. For X-Trans.
        float noise_scale = 0.0f;
        float noise_offset = 0.0f;
        /// For Bayer: the colours are filled in after sqrt(x + curve), with x from black to white of green as 0 to 1, which gives fewer
        /// false colours at edges. The larger, the straighter it is. 0 is without.
        float curve = 0.0f;
    };

    class RGBLinearize
    {
    public:
        RGBLinearize(napalm::Context & ctx);
        RGBLinearize(const RGBLinearize &) = delete;
        RGBLinearize & operator =(const RGBLinearize &) = delete;
        ~RGBLinearize();
        /// linearize raw camera bayer data. All samples get the same black, before anything is cut
        void linearize(
            const napalm::Img * input, /// raw camera data
            napalm::Img * linearized_out, /// linearized output
            const color::LinearizationInfo & linearize_info,
            napalm::Buffer * lut = nullptr, /// lut can be nullptr
            bool keep_black = false, /// only divide by the white level without the largest offset of the black, so that no value below black is lost
            int32_t device_queue_id = 0);
        /// The same for 16-bit samples, whose rows follow each other in the buffer.
        void linearize(const napalm::Buffer & samples, size_t first_byte, int32_t samples_per_row, napalm::Img & linearized_out,
            const color::LinearizationInfo & linearize_info, napalm::Buffer * lut, bool keep_black);
        ///demosaic linearized camera raw data
        void demosaic(
            napalm::Img * linearized_in, /// linearized output
            napalm::Img * linear_rgb__out,
            const color::MosaicInfo & mosaic_info,
            const DemosaicSettings & settings = {},
            int32_t device_queue_id = 0);
        /// For photos that have three colours for each pixel already: the part that starts at the first pixel, with the size of the
        /// output. Outside of the photo it is mirrored.
        void copyColours(const napalm::Img & photo, napalm::Img & output, napalm::ImgRegion first);
    private:
        class Private;
        std::unique_ptr<Private> m_private;
    };
}
