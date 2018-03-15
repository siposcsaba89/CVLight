#include "../include/CVLight/cv_light.h"
#include <CVLight/cv_light.h>
#include <napalm/gen/programs/convolv.h>
#include <napalm/gen/programs/demosaic_dfpd.h>
#include <napalm/gen/programs/linearize.h>

namespace cvl
{
    Eigen::Vector2f XYZ2xy(const Eigen::Vector3f & XYZ)
    {
        float sum = XYZ.sum();
        if (sum > 0.0f)
        {
            return Eigen::Vector2f(XYZ.x() / sum, XYZ.y() / sum);
        }
        else
            return Eigen::Vector2f(0.33242f, 0.34743f);

    }
    Eigen::Vector3f xy2XYZ(const Eigen::Vector2f & xy)
    {
        float x = clamp(xy.x(), 0.000001f, 0.999999999f);
        float y = clamp(xy.y(), 0.000001f, 0.999999999f);

        if (x + y > 0.9999999f)
        {
            float scale = 0.9999999f / (x + y);
            x *= scale;
            y *= scale;
        }
        return Eigen::Vector3f(x / y, 1.0f, (1 - x - y) / y);
    }
    Eigen::Matrix3f createPCSMatrix(const Eigen::Matrix3f & T_pcs)
    {
        Eigen::Vector3f W1 = T_pcs * Eigen::Vector3f(1.0f, 1.0f, 1.0f);
        Eigen::Vector3f W2 = cvl::xy2XYZ(D50_white_xy);

        Eigen::Vector3f scale(
            W2(0) / W1(0),
            W2(1) / W1(1),
            W2(2) / W1(2));

        Eigen::Matrix3f T_PCS_from = scale.asDiagonal() * T_pcs;
        return T_PCS_from.inverse();
    }
    Eigen::Vector3f rgb2hsv(const Eigen::Vector3f & rgb)
    {
        Eigen::Vector3f hsv;
        hsv.z() = std::max(rgb.x(), std::max(rgb.y(), rgb.z()));

        float gap = hsv.z() - std::min(rgb.x(), std::min(rgb.y(), rgb.z()));

        if (gap > 0.0f)
        {
            if (rgb.x() == hsv.z())
            {
                hsv.x() = (rgb.y() - rgb.z()) / gap;
                if (hsv.x() < 0.0f)
                {
                    hsv.x() += 6.0f;
                }
            }
            else if (rgb.y() == hsv.z())
            {
                hsv.x() = 2.0f + (rgb.z() - rgb.x()) / gap;
            }
            else
            {
                hsv.x() = 4.0f + (rgb.x() - rgb.y()) / gap;
            }
            hsv.y() = gap / hsv.z();
        }
        else
        {
            hsv.x() = 0.0f;
            hsv.y() = 0.0f;
        }
        return hsv;
    }
    Eigen::Vector3f hsv2rgb(const Eigen::Vector3f & hsv)
    {
        Eigen::Vector3f hsv2 = hsv, rgb;
        if (hsv2.y() > 0.0f)
        {

            if (hsv2.x() < 0.0f)
                hsv2.x() += 6.0f;

            if (hsv2.x() >= 6.0f)
                hsv2.x() -= 6.0f;

            int32_t  i = (int32_t)hsv2.x();
            float f = hsv2.x() - (float)i;

            float p = hsv2.z() * (1.0f - hsv.y());

#define q	(hsv2.z() * (1.0f - hsv2.y() * f))
#define t	(hsv2.z() * (1.0f - hsv2.y() * (1.0f - f)))

            switch (i)
            {
            case 0: rgb.x() = hsv2.z(); rgb.y() = t; rgb.z() = p; break;
            case 1: rgb.x() = q; rgb.y() = hsv2.z(); rgb.z() = p; break;
            case 2: rgb.x() = p; rgb.y() = hsv2.z(); rgb.z() = t; break;
            case 3: rgb.x() = p; rgb.y() = q; rgb.z() = hsv2.z(); break;
            case 4: rgb.x() = t; rgb.y() = p; rgb.z() = hsv2.z(); break;
            case 5: rgb.x() = hsv2.z(); rgb.y() = p; rgb.z() = q; break;
            }

#undef q
#undef t
        }
        else
        {
            rgb.x() = hsv.z();
            rgb.y() = hsv.z();
            rgb.z() = hsv.z();
        }
        return rgb;
    }
    Eigen::Matrix3f BradfordCromaticAdaptationMatrix(
        const Eigen::Vector3f & C_source_WXYZ, 
        const Eigen::Vector3f & C_destination_WXYZ)
    {
        Eigen::Matrix3f MA; Eigen::Matrix3f MA_inv;
        MA << 
            0.8951000f, 0.2664000f, -0.1614000f,
            -0.7502000f, 1.7135000f, 0.0367000f,
            0.0389000f, -0.0685000f, 1.0296000f;
        MA_inv <<
            0.9869929f, -0.1470543f, 0.1599627f,
            0.4323053f, 0.5183603f, 0.0492912f,
            -0.0085287f, 0.0400428f, 0.9684867f;
            
        Eigen::Vector3f PS = MA * C_source_WXYZ;
        PS  << 1.0f / PS.x(), 1.0f / PS.y(), 1.0f / PS.z();
        Eigen::Vector3f PD = MA * C_destination_WXYZ;
        
        PS.x() = std::max(PS.x(), 0.0f);
        PS.y() = std::max(PS.y(), 0.0f);
        PS.z() = std::max(PS.z(), 0.0f);
        PD.x() = std::max(PD.x(), 0.0f);
        PD.y() = std::max(PD.y(), 0.0f);
        PD.z() = std::max(PD.z(), 0.0f);
        //maybe some error checking should go here
        Eigen::Matrix3f T_CA = MA_inv * PD.asDiagonal() * (PS).asDiagonal() * MA;
        return T_CA;
    }

    Eigen::Vector3f CCTTransformToCIExy(float ct)
    {
        Eigen::Vector3f xyY;

        xyY.y() = 1.0f;
        double x = 0;

        double ctd = ct;

        if (ctd >= 1600.0 && ctd < 4000.0)
        {
            x =
                -0.2661239 * 1000000000 / (ctd * ctd * ctd)
                - 0.234358f * 1000000 / (ctd * ctd)
                + 0.8776956f * 1000 / ctd
                + 0.17991f;
        }
        else if (ctd >= 4000.0 && ctd < 20000.0)
        {
            x =
                -3.0258469 * 1000000000 / (ctd * ctd * ctd)
                + 2.1070379 * 1000000 / (ctd * ctd)
                + 0.2226347 * 1000 / ctd
                + 0.24039f;

        }

        double y = 0.0;
        if (ctd >= 1600.0 && ctd < 2222.0)
        {
            y =
                -1.1063814 * x * x * x
                - 1.34811020 * x * x
                + 2.18555832 * x
                - 0.20219683;
        }
        else if (ctd >= 2222.0 && ctd < 4000.0)
        {
            y =
                -0.9549476 * x * x * x
                - 1.37418593 * x * x
                + 2.09137015 * x
                - 0.16748867;
        }
        else if (ctd >= 4000.0 && ctd < 20000.0)
        {
            y =
                3.081758 * x * x * x
                - 5.8733867 * x * x
                + 3.75112997 * x
                - 0.37001483;
        }

        xyY.x() = float(x);
        xyY.z() = float(y);

        return xyY;
    }

    float CIExyToCCT(const Eigen::Vector2f & xy)
    {

        double xe = 0.3366;
        double ye = 0.1735;
        double n = (xy.x() - xe) / (xy.y() - ye);
        double A0 = -949.86315,
            A1 = 6253.80338,
            t1 = 0.92159,
            A2 = 28.70599,
            t2 = 0.20039,
            A3 = 0.00004,
            t3 = 0.07125;
        float ct = float(
            A0 + A1 * std::exp(-n / t1) + A2 * std::exp(-n / t2) + A3 * exp(-n / t3)
            );
        return ct;
    }

    void findInterpolationCoefficients(
        const float calibColortemp1,
        const float calibColortemp2,
        const float userColortemp,
        float & alfa)
    {
        if (userColortemp <= calibColortemp1)
        {
            alfa = 1.0f;
        }
        else if (userColortemp > calibColortemp1 && userColortemp < calibColortemp2)
        {

            alfa = ((1.0f / userColortemp) - (1.0f / calibColortemp2)) /
                ((1.0f / calibColortemp1) - (1.0f / calibColortemp2));
            //Eigen::Vector3f calibColorTemp1_xyY = CCTTransformToCIExy(calibColortemp1);
            //Eigen::Vector3f calibColorTemp2_xyY = CCTTransformToCIExy(calibColortemp2);
            //Eigen::Vector3f userColorTemp_xyY = CCTTransformToCIExy(userColortemp);
            //
            //
            ////need to check inverse
            //float det = 1.0f / (calibColorTemp1_xyY.x() * calibColorTemp2_xyY.z() - calibColorTemp2_xyY.x() * calibColorTemp1_xyY.z());
            //alfa = det * (calibColorTemp2_xyY.z() * userColorTemp_xyY.x() - calibColorTemp2_xyY.x() * userColorTemp_xyY.z());
            //beta = det * (-calibColorTemp1_xyY.z() * userColorTemp_xyY.x() + calibColorTemp1_xyY.x() * userColorTemp_xyY.z());
            //
            //
            //
            //float x3 = alfa * calibColorTemp1_xyY.x() + beta * calibColorTemp2_xyY.x();
            //float y3 = alfa * calibColorTemp1_xyY.z() + beta * calibColorTemp2_xyY.z();
            printf(" interpolation coeffs:  %f \n", alfa );
        }
        else
        {
            alfa = 0.0f;
        }

    }



    Eigen::Vector2f CameraNeutralToCIExyWB(
        const Eigen::Vector3f & camera_neutral,
        const Eigen::Matrix3f & T_CM1, 
        const Eigen::Matrix3f & T_CM2,
        const float calibColortemp1,
        const float calibColortemp2)
    {
   
        Eigen::Vector2f start_it(0.33242f, 0.34743f); // xy color white for dng 5500
        float alpha = 0.0f;
        Eigen::Vector2f prev_val(0.0f, 0.0f);
        Eigen::Matrix3f T_Cam_XYZ;
        int max_iter = 100;
        int i = 0;
        while ((start_it - prev_val).norm() > 0.00001f && i < max_iter)
        {
            prev_val = start_it;
            float color_temp = CIExyToCCT(start_it);
            findInterpolationCoefficients(calibColortemp1, calibColortemp2, color_temp, alpha);
            
            T_Cam_XYZ = alpha * T_CM1 + (1 - alpha) * T_CM2;
            start_it = XYZ2xy(T_Cam_XYZ.inverse() * camera_neutral);
            
            ++i;

            if (i == max_iter)
            {
                printf("CameraNeutralToCiexyWB cannot converge, max iteration (%d) reached \n", max_iter);
                start_it = (prev_val + start_it) / 2.0f;
            }
            
        }
        
        return start_it;
    }

    Eigen::Matrix3f T_XYZ_D50_Cam(const Eigen::Matrix3f * T_FM,
        const Eigen::Matrix3f & T_AB, 
        const Eigen::Matrix3f * T_CC, 
        const Eigen::Matrix3f * T_CM, 
        float calib_color_temp1,
        float calib_color_temp2, 
        float user_color_temp)
    {
        float alpha, beta;
        findInterpolationCoefficients(calib_color_temp1, calib_color_temp2, user_color_temp, alpha);
        
        Eigen::Matrix3f T_XYZ_D50_Cam_mat;
        Eigen::Vector3f camNeutralxyZ = CCTTransformToCIExy(user_color_temp);
        float scale = 1.0f / camNeutralxyZ.z();
        Eigen::Matrix3f T_Cam_XYZ = T_AB * (alpha * T_CC[0] + beta * T_CC[1]) * (alpha * T_CM[0] + beta * T_CM[1]);
        Eigen::Vector3f sourceWhiteBalance = /*T_Cam_XYZ */ Eigen::Vector3f(camNeutralxyZ.x() * scale, 1.0f, (1 - camNeutralxyZ.x() - camNeutralxyZ.z()) * scale);
        Eigen::Vector3f cameraNeutral = Eigen::Vector3f(camNeutralxyZ.x(), 1.0f, camNeutralxyZ.z());
        cameraNeutral /= cameraNeutral.y();
        if (T_FM)
        {
            Eigen::Matrix3f T_CC_AB = (T_AB * (alpha * T_CC[0] + beta * T_CC[1])).inverse();
            Eigen::Vector3f ref_neutral = T_CC_AB * cameraNeutral;
            Eigen::Matrix3f D = (ref_neutral.asDiagonal()).inverse();
            T_XYZ_D50_Cam_mat = (alpha * T_FM[0] + beta * T_FM[1]) * D * T_CC_AB;
        }
        else
        {
            Eigen::Matrix3f T_CA = BradfordCromaticAdaptationMatrix(sourceWhiteBalance, XYZD50_white);

            T_XYZ_D50_Cam_mat = T_CA * T_Cam_XYZ.inverse();
        }

        return T_XYZ_D50_Cam_mat;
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
void linerize(napalm::Context * ctx, const napalm::Img * input, napalm::Img * output,
    napalm::Buffer * lut, int32_t lut_size, const LinearizationInfo & linearize_info)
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
   
}
}

