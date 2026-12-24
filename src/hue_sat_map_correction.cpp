#include "CVLight/hue_sat_map_correction.h"
#include <array>
#include <napalm/gen/programs/hsv_map_correct.h>

namespace cvl
{
    class HSVCorrection::Private
    {
    public:
        Private(napalm::Context & ctx):
            hsv_correctin(*napalm::ProgramStore::create(&ctx)),
            no_base(ctx.createImg(napalm::ImgFormat(napalm::IMG_CHANNEL_FORMAT_RGBA, napalm::DATA_TYPE_FLOAT), napalm::ImgRegion(1, 1))),
            no_base_numbers(ctx.createBuffer(BASE_NUMBERS * sizeof(float), napalm::MEM_FLAG_READ_ONLY))
        {
            const std::array<float, BASE_NUMBERS> zeros{};
            no_base->write(zeros.data());
            no_base_numbers->write(zeros.data());
        }
        static constexpr size_t BASE_NUMBERS = 6;
        napalm::gen::hsv_map_correct hsv_correctin;
        std::unique_ptr<napalm::Img> no_base; /// a kernel needs an image also when it does not read it
        std::unique_ptr<napalm::Buffer> no_base_numbers;
    };

    HSVCorrection::HSVCorrection(napalm::Context & ctx) :
        m_private(new Private(ctx)),
        m_ctx(ctx)
    {
    }

    HSVCorrection::~HSVCorrection()
    {
    }

    void HSVCorrection::operator()(
        const napalm::Img * cam_linear_RGB, /// raw camera RGB
        napalm::Img * hsv_corrected_linear_RGB, /// hsv corrected linear RGB
        napalm::Buffer * d_RGB_cam, /// cam rgb to adbobe pro RGB matrix
        napalm::Buffer * d_camera_white, /// cam rgb of white, brighter values are clipped to it
        napalm::Buffer * d_T_Sensor_Preview, /// convert from preview coords to sensor coords
        const napalm::Img * d_hue_sat_map_corr,
        float white,
        float black,
        float min_black,
        const napalm::Img * d_look_table,
        int32_t device_queue_id,
        int32_t first_row,
        float headroom,
        const napalm::Img * light_base,
        napalm::Buffer * d_base)
    {
        if (!light_base)
        {
            light_base = m_private->no_base.get();
            d_base = m_private->no_base_numbers.get();
        }
        int32_t w = hsv_corrected_linear_RGB->img_size.x;
        int32_t h = hsv_corrected_linear_RGB->img_size.y;
        const int loc_size_x = 16;
        const int loc_size_y = 16;

        if (d_look_table && d_hue_sat_map_corr)
        {
            m_private->hsv_correctin("hue_sat_correction_kernel")(
                device_queue_id,
                napalm::ImgRegion(w, h).getBlocks(loc_size_x, loc_size_y),
                napalm::ImgRegion(loc_size_x, loc_size_y),
                cam_linear_RGB,
                hsv_corrected_linear_RGB,
                d_RGB_cam,
                d_camera_white,
                d_T_Sensor_Preview,
                first_row,
                light_base,
                d_base,
                headroom,
                d_hue_sat_map_corr,
                white,
                black,
                min_black,
                d_look_table);
        }
        else if (d_look_table)
        {
            m_private->hsv_correctin("hue_sat_map_lt_kernel")(
                device_queue_id,
                napalm::ImgRegion(w, h).getBlocks(loc_size_x, loc_size_y),
                napalm::ImgRegion(loc_size_x, loc_size_y),
                cam_linear_RGB,
                hsv_corrected_linear_RGB,
                d_RGB_cam,
                d_camera_white,
                d_T_Sensor_Preview,
                first_row,
                light_base,
                d_base,
                headroom,
                white,
                black,
                min_black,
                d_look_table);
        }
        else if (d_hue_sat_map_corr)
        {
            m_private->hsv_correctin("hue_sat_map_kernel")(
                device_queue_id,
                napalm::ImgRegion(w, h).getBlocks(loc_size_x, loc_size_y),
                napalm::ImgRegion(loc_size_x, loc_size_y),
                cam_linear_RGB,
                hsv_corrected_linear_RGB,
                d_RGB_cam,
                d_camera_white,
                d_T_Sensor_Preview,
                first_row,
                light_base,
                d_base,
                headroom,
                d_hue_sat_map_corr,
                white,
                black,
                min_black);
        }
        else
        {
            m_private->hsv_correctin("rgb_exposure_ramp_kernel")(
                device_queue_id,
                napalm::ImgRegion(w, h).getBlocks(loc_size_x, loc_size_y),
                napalm::ImgRegion(loc_size_x, loc_size_y),
                cam_linear_RGB,
                hsv_corrected_linear_RGB,
                d_RGB_cam,
                d_camera_white,
                d_T_Sensor_Preview,
                first_row,
                light_base,
                d_base,
                headroom,
                white,
                black,
                min_black);
        }

    }

    void HSVCorrection::halfSize(
        const napalm::Img * cam_linear_RGB,
        napalm::Img * smaller,
        napalm::Buffer * d_camera_white,
        int32_t device_queue_id)
    {
        halfSize(cam_linear_RGB, smaller, d_camera_white, {0, 0, 0}, smaller->img_size, device_queue_id);
    }

    void HSVCorrection::halfSize(
        const napalm::Img * cam_linear_RGB,
        napalm::Img * smaller,
        napalm::Buffer * d_camera_white,
        const napalm::ImgRegion & first,
        const napalm::ImgRegion & size,
        int32_t device_queue_id)
    {
        const int loc_size_x = 16;
        const int loc_size_y = 16;
        m_private->hsv_correctin("half_size_kernel")(
            device_queue_id,
            napalm::ImgRegion(size.x, size.y).getBlocks(loc_size_x, loc_size_y),
            napalm::ImgRegion(loc_size_x, loc_size_y),
            cam_linear_RGB,
            smaller,
            d_camera_white,
            first.x,
            first.y);
    }
}
