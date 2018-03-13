#include "../include/CVLight/cv_light.h"
#include <CVLight/cv_light.h>
#include <napalm/gen/programs/convolv.h>
#include <napalm/gen/programs/demosaic_dfpd.h>
#include <napalm/gen/programs/linearize.h>

namespace cvl
{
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

    float CIExyToCCT(const Eigen::Vector3f & xyY)
    {

        double xe = 0.3366;
        double ye = 0.1735;
        double n = (xyY.x() - xe) / (xyY.z() - ye);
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
        return 0.0f;
    }

    void findInterpolationCoefficients(
        const float calibColortemp1,
        const float calibColortemp2,
        const float userColortemp,
        float & alfa,
        float & beta)
    {
        if (userColortemp <= calibColortemp1)
        {
            alfa = 1.0f;
            beta = 0.0f;
        }
        else if (userColortemp > calibColortemp1 && userColortemp < calibColortemp2)
        {
            Eigen::Vector3f calibColorTemp1_xyY = CCTTransformToCIExy(calibColortemp1);
            Eigen::Vector3f calibColorTemp2_xyY = CCTTransformToCIExy(calibColortemp2);
            Eigen::Vector3f userColorTemp_xyY = CCTTransformToCIExy(userColortemp);
            

            //need to check inverse
            float det = 1.0f / (calibColorTemp1_xyY.x() * calibColorTemp2_xyY.z() - calibColorTemp2_xyY.x() * calibColorTemp1_xyY.z());
            alfa = det * (calibColorTemp2_xyY.z() * userColorTemp_xyY.x() - calibColorTemp2_xyY.x() * userColorTemp_xyY.z());
            beta = det * (-calibColorTemp1_xyY.z() * userColorTemp_xyY.x() + calibColorTemp1_xyY.x() * userColorTemp_xyY.z());

            

            float x3 = alfa * calibColorTemp1_xyY.x() + beta * calibColorTemp2_xyY.x();
            float y3 = alfa * calibColorTemp1_xyY.z() + beta * calibColorTemp2_xyY.z();
            printf("%f == %f, %f == %f, alpha = %f, beta = %f \n", x3, userColorTemp_xyY.x(), y3, userColorTemp_xyY.z(), alfa, beta);
        }
        else
        {
            alfa = 0.0f;
            beta = 1.0f;
        }

    }

    Eigen::Vector3f CameraNeutralToCIExyWB(
        const Eigen::Vector3f & camera_neutral, 
        const Eigen::Matrix3f & T_AB, 
        const Eigen::Matrix3f & T_CC1, 
        const Eigen::Matrix3f & T_CC2, 
        const Eigen::Matrix3f & T_CM1, 
        const Eigen::Matrix3f & T_CM2,
        const float calibColortemp1,
        const float calibColortemp2)
    {
   
        Eigen::Vector3f start_it(0.33242f, 1.0f, 0.34743f);
        float alpha, beta;
        Eigen::Vector3f prev_val(0.0f, 1.0f, 0.0f);
        Eigen::Matrix3f T_Cam_XYZ;
        Eigen::Vector3f P_XYZ;
        int max_iter = 100;
        int i = 0;
        while ((start_it - prev_val).norm() > 0.01f && i < max_iter)
        {
            prev_val = start_it;
            float color_temp = CIExyToCCT(start_it);
            findInterpolationCoefficients(calibColortemp1, calibColortemp2, color_temp, alpha, beta);
            
            T_Cam_XYZ = T_AB * (alpha * T_CC1 + beta * T_CC2) * (alpha * T_CM1 + beta * T_CM2);
            P_XYZ = T_Cam_XYZ.inverse() * camera_neutral;
            float n = P_XYZ.sum();
            start_it.x() = P_XYZ.x() / n;
            start_it.y() = P_XYZ.y() / n;
            ++i;

            if (i == max_iter)
                printf("CameraNeutralToCiexyWB cannot converge, max iteration (%d) reached \n", max_iter);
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
        findInterpolationCoefficients(calib_color_temp1, calib_color_temp2, user_color_temp, alpha, beta);
        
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
    napalm::Buffer * d_sRGB_cam)
{
    napalm::gen::demosaic_dfpd demosaic(*napalm::ProgramStore::create(ctx));
    int32_t w = output->img_size.x;
    int32_t h = output->img_size.y;
    const int loc_size_x = 16;
    const int loc_size_y = 16;
    demosaic("dfpd_demosaic_image_image_avalue_kernel")(0,
        napalm::ImgRegion(w, h).getBlocks(loc_size_x, loc_size_y),
        napalm::ImgRegion(loc_size_x, loc_size_y),
        input, output, int32_t(mosaic_info.pattern), w, h,
        d_sRGB_cam);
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

