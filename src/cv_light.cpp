#include "../include/CVLight/cv_light.h"
#include <CVLight/cv_light.h>
#include <napalm/gen/programs/convolv.h>
#include <napalm/gen/programs/demosaic_dfpd.h>
#include <napalm/gen/programs/linearize.h>

namespace cvl
{


std::vector<float> split_spline(const std::vector<Eigen::Vector2f> & data)
{
    // This code computes the unique curve such that:
    //		It is C0, C1, and C2 continuous
    //		The second derivative is zero at the end points

    int count = (int)data.size();

    assert(count >= 2 && "Too few points");

    int start = 0;
    int end = count;

    float A = data[start + 1].x() - data[start].x();
    float B = (data[start + 1].y() - data[start].y()) / A;

    std::vector<float> S;
    S.resize(count);

    S[start] = B;

    int j;

    // Slopes here are a weighted average of the slopes
    // to each of the adjcent control points.

    for (j = start + 2; j < end; ++j)
    {

        float C = data[j].x() - data[j - 1].x();
        float D = (data[j].y() - data[j - 1].y()) / C;

        S[j - 1] = (B * C + D * A) / (A + C);

        A = C;
        B = D;

    }

    S[end - 1] = 2.0f * B - S[end - 2];
    S[start] = 2.0f * S[start] - S[start + 1];

    if ((end - start) > 2)
    {

        std::vector<float> E;
        std::vector<float> F;
        std::vector<float> G;

        E.resize(count);
        F.resize(count);
        G.resize(count);

        F[start] = 0.5f;
        E[end - 1] = 0.5f;
        G[start] = 0.75f * (S[start] + S[start + 1]);
        G[end - 1] = 0.75f * (S[end - 2] + S[end - 1]);

        for (j = start + 1; j < end - 1; ++j)
        {

            A = (data[j + 1].x() - data[j - 1].x()) * 2.0f;

            E[j] = (data[j + 1].x() - data[j].x()) / A;
            F[j] = (data[j].x() - data[j - 1].x()) / A;
            G[j] = 1.5f * S[j];

        }

        for (j = start + 1; j < end; ++j)
        {

            A = 1.0f - F[j - 1] * E[j];

            if (j != end - 1) F[j] /= A;

            G[j] = (G[j] - G[j - 1] * E[j]) / A;

        }

        for (j = end - 2; j >= start; --j)
            G[j] = G[j] - F[j] * G[j + 1];

        for (j = start; j < end; ++j)
            S[j] = G[j];

    }
    return S;
}

inline float EvaluateSplineSegment(
    float x,
    float x0,
    float y0,
    float s0,
    float x1,
    float y1,
    float s1)
{

    float A = x1 - x0;

    float B = (x - x0) / A;

    float C = (x1 - x) / A;

    float D = ((y0 * (2.0f - C + B) + (s0 * A * B)) * (C * C)) +
        ((y1 * (2.0f - B + C) - (s1 * A * C)) * (B * B));

    return D;

}

float eval_spline_segment(const std::vector<float> & S,
    const std::vector<Eigen::Vector2f> & data,
    float x)
{
    int count = (int)S.size();

    // Check for off each end of point list.

    if (x <= data[0].x())
        return data[0].y();

    if (x >= data[count - 1].x())
        return data[count - 1].y();

    // Binary search for the index.

    int lower = 1;
    int upper = count - 1;

    while (upper > lower)
    {

        int mid = (lower + upper) >> 1;

        if (x == data[mid].x())
        {
            return data[mid].y();
        }

        if (x > data[mid].x())
            lower = mid + 1;
        else
            upper = mid;

    }

    assert(upper == lower && "Binary search error in point list");

    int j = lower;

    // X [j - 1] < x <= X [j]
    // A is the distance between the X [j] and X [j - 1]
    // B and C describe the fractional distance to either side. B + C = 1.

    // We compute a cubic spline between the two points with slopes
    // S[j-1] and S[j] at either end. Specifically, we compute the 1-D Bezier
    // with control values:
    //
    //		Y[j-1], Y[j-1] + S[j-1]*A, Y[j]-S[j]*A, Y[j]

    return EvaluateSplineSegment(x,
        data[j - 1].x(),
        data[j - 1].y(),
        S[j - 1],
        data[j].x(),
        data[j].y(),
        S[j]);
}



    void convolv(napalm::Context * ctx, const napalm::Buffer * input, napalm::Buffer * output,
    int width, int height, int channel_count, 
    const napalm::Buffer * kernel_data, int k_width, int k_height, int stream_idx)
{
    napalm::gen::convolv convolv(*napalm::ProgramStore::create(ctx));

    const int loc_size_x = 16;
    const int loc_size_y = 16;
    if (k_width == 3 && k_height == 3)
    {
        convolv("convolv_buff_3x3")(stream_idx,
            napalm::ImgRegion((width + loc_size_x - 1) / loc_size_x, (height + loc_size_y - 1) / loc_size_y),
            napalm::ImgRegion(loc_size_x, loc_size_y),
            input, output, width, height, channel_count, kernel_data);
    }
    else if (k_width == 5 && k_height == 5)
    {
        convolv("convolv_buff_5x5")(stream_idx,
            napalm::ImgRegion((width + loc_size_x - 1) / loc_size_x, (height + loc_size_y - 1) / loc_size_y),
            napalm::ImgRegion(loc_size_x, loc_size_y),
            input, output, width, height, channel_count, kernel_data);
    }
    else
    {
        convolv("convolv_buff_nxn")(stream_idx,
            napalm::ImgRegion((width + loc_size_x - 1) / loc_size_x, (height + loc_size_y - 1) / loc_size_y),
            napalm::ImgRegion(loc_size_x, loc_size_y),
            input, output, width, height, channel_count, kernel_data, k_width, k_height);
    }
}
void convolv(napalm::Context * ctx, const napalm::Img * input, napalm::Img * output, const napalm::Buffer * kernel_data, int k_width, int k_height, int stream_idx)
{
    napalm::gen::convolv convolv(*napalm::ProgramStore::create(ctx));
    int32_t w = output->img_size.x;
    int32_t h = output->img_size.y;
    const int loc_size_x = 16;
    const int loc_size_y = 16;
    if (k_width == 3 && k_height == 3)
    {
        convolv("convolv_img_3x3")(stream_idx,
            napalm::ImgRegion((w + loc_size_x - 1) / loc_size_x, 
            (h + loc_size_y - 1) / loc_size_y),
            napalm::ImgRegion(loc_size_x, loc_size_y),
            input, output, w, h, kernel_data);
    }
    else if (k_width == 5 && k_height == 5)
    {
        convolv("convolv_img_5x5")(stream_idx,
            napalm::ImgRegion((w + loc_size_x - 1) / loc_size_x, 
            (h + loc_size_y - 1) / loc_size_y),
            napalm::ImgRegion(loc_size_x, loc_size_y),
            input, output, w, h, kernel_data);
    }
    else
    {
        convolv("convolv_img_nxn")(stream_idx,
            napalm::ImgRegion((w + loc_size_x - 1) / loc_size_x, 
            (h + loc_size_y - 1) / loc_size_y),
            napalm::ImgRegion(loc_size_x, loc_size_y),
            input, output, w, h, kernel_data, k_width, k_height);
    }
}

void calculateLookUpTable(
    const std::vector<Eigen::Vector2f> & control_points,
    TableF & lut,
    LUTCurveType lut_type,
    int width,
    int height)
{
    auto tmp = control_points;
    std::sort(tmp.begin(), tmp.end(), [](const Eigen::Vector2f & v1,
        const Eigen::Vector2f & v2) -> bool {return v1.x() < v2.x(); });

    switch (lut_type)
    {
    case cvl::LUT_CURVE_TYPE_SPLINE:
    {
        std::vector<float> poly = split_spline(tmp);
        lut.height = height;
        lut.width = width;
        lut.table_data.resize(lut.width);
        for (size_t i = 0; i < lut.width; ++i)
        {
            float v = i / 1024.0f;
            lut.table_data[i] = eval_spline_segment(poly, tmp, v);

        }
        break;
    }
    case cvl::LUT_CURVE_TYPE_LINEAR:
        assert(false && "not yet implemented!");
        std::runtime_error("not yet implemented");
        break;
    default:
        assert(false && "unknown LUTCurveType");
        std::runtime_error("unknown LUTCurveType");
        break;
    }
}

void demosaic(napalm::Context * ctx, const napalm::Img * input, 
    napalm::Img * output, 
    const MosaicInfo & mosaic_info,
    napalm::Buffer * d_bayer_pattern_matrix,
    napalm::Buffer * d_RGB_cam,
    napalm::Img * d_hue_sat_map_corr,
    int32_t hue_divisions,
    int32_t sat_divisions,
    int32_t val_divisions,
    float white,
    float black,
    float min_black,
    napalm::Img * d_look_table,
    int32_t look_hue_divisions,
    int32_t look_sat_divisions,
    int32_t look_val_divisions,
    //tone mapping params
    float tone_exposure,
    napalm::Img * d_tone_mapping_table,
    int32_t tone_mapping_table_size,
    napalm::Buffer * d_Final_RGB)
{
    napalm::gen::demosaic_dfpd demosaic(*napalm::ProgramStore::create(ctx));
    int32_t w = output->img_size.x;
    int32_t h = output->img_size.y;
    const int loc_size_x = 16;
    const int loc_size_y = 16;
    demosaic("dfpd_demosaic_image_image_avalue_kernel")(0,
        napalm::ImgRegion(w, h).getBlocks(loc_size_x, loc_size_y),
        napalm::ImgRegion(loc_size_x, loc_size_y),
        input, 
        output, 
        int32_t(mosaic_info.pattern),
        w, 
        h,
        d_RGB_cam,
        d_hue_sat_map_corr,
        hue_divisions,
        sat_divisions,
        val_divisions,
        white,
        black,
        min_black,
        d_look_table,
        look_hue_divisions,
        look_sat_divisions,
        look_val_divisions,
        tone_exposure,
        d_tone_mapping_table,
        tone_mapping_table_size,
        d_Final_RGB);
}

void linerize(napalm::Context * ctx, const napalm::Img * input, 
    napalm::Img * output,
    const LinearizationInfo & linearize_info,
    napalm::Buffer * lut)
{
    float black_level = linearize_info.black_delta_h + linearize_info.black_delta_v +
        linearize_info.black_level;
    float scale = 1.0f / (linearize_info.white_level - black_level);
    
    black_level *= scale;

    scale *= 65535;

    napalm::gen::linearize linearize(*napalm::ProgramStore::create(ctx));
    int32_t w = linearize_info.active_area.w;
    int32_t h = linearize_info.active_area.h;
    const int loc_size_x = 16;
    const int loc_size_y = 16; 
    
    if (lut) 
    {
        linearize("linearize_with_lut")(0,
            napalm::ImgRegion(w, h).getBlocks(loc_size_x, loc_size_y),
            napalm::ImgRegion(loc_size_x, loc_size_y),
            input, output, black_level, scale,
            lut,
            int32_t(linearize_info.linearization_table.size()),
            linearize_info.active_area.x, linearize_info.active_area.y,
            linearize_info.active_area.w, linearize_info.active_area.h);
    
    }
    else
    {
        linearize("linearize")(0,
            napalm::ImgRegion(w, h).getBlocks(loc_size_x, loc_size_y),
            napalm::ImgRegion(loc_size_x, loc_size_y),
            input, output, black_level, scale,
            linearize_info.active_area.x, linearize_info.active_area.y,
            linearize_info.active_area.w, linearize_info.active_area.h);
    }
}
}

