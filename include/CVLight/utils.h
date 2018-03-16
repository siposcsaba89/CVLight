#pragma once
#include <Eigen/Dense>
#include <vector>

namespace cvl
{
    const Eigen::Vector2f D50_white_xy(0.3457f, 0.3585f);

    template <typename T>
    struct Table
    {
        std::vector<T> table_data;
        int32_t width = 0;
        int32_t height = 0;
        inline bool empty() const { return table_data.empty(); }
        inline const T * data() const { return table_data.data(); }
        inline T * data() { return table_data.data(); }
    };

    typedef Table<float> TableF;
    typedef Table<int32_t> TableI32;
    typedef Table<uint16_t> TableU16;
    typedef Table<uint8_t> TableU8;


    template<typename T>
    struct Rect2
    {
        T x = T(0);
        T y = T(0);
        T w = T(0);
        T h = T(0);

        T area() { return w * h; }

        Rect2(T xx = T(0), T yy = T(0), T ww = T(0), T hh = T(0)) :
            x(xx), y(yy), w(ww), h(hh) {}
    };

    typedef Rect2<float> Rect2f;
    typedef Rect2<int32_t> Rect2i;

    template<class T, class Compare>
    constexpr const T& clamp(const T& v, const T& lo, const T& hi, Compare comp)
    {
        return assert(!comp(hi, lo)),
            comp(v, lo) ? lo : comp(hi, v) ? hi : v;
    }
    template<class T>
    constexpr const T& clamp(const T& v, const T& lo, const T& hi)
    {
        return clamp(v, lo, hi, std::less<>());
    }

    Eigen::Vector2f XYZ2xy(const Eigen::Vector3f & XYZ);
    Eigen::Vector3f xy2XYZ(const Eigen::Vector2f & xy);

    Eigen::Vector3f rgb2hsv(const Eigen::Vector3f & rgb);
    Eigen::Vector3f hsv2rgb(const Eigen::Vector3f & hsv);

    /// pcs - d50 white color soace
    /// create transformation matrix T_Matrix_PCS, transform color by the given matrix from D50 white 
    Eigen::Matrix3f T_Matrix_PCS(const Eigen::Matrix3f & T_color_mat);


    /// transform colorXYZ source white to colorXYZ destination white
    Eigen::Matrix3f BradfordCromaticAdaptationMatrix(
        const Eigen::Vector3f & C_source_WXYZ,
        const Eigen::Vector3f & C_destination_WXYZ);

    Eigen::Vector2f CCT2xy(float color_temperature);
    float xy2CCT(const Eigen::Vector2f & xy); ///color correlation temperature

    ///find scaling coefficient like alfa * T_M1 + (1-alfa) * T_M2
    float findLinearInterpolationCoefficient(
        const float calibColortemp1,
        const float calibColortemp2,
        const float userColortemp
    );

    Eigen::Vector2f cameraNeutralToXy(
        const Eigen::Vector3f & camera_neutral,
        const Eigen::Matrix3f & T_ColorMatrix1,
        const Eigen::Matrix3f & T_ColorMatrix2,
        const float calibColortemp1,
        const float calibColortemp2);

}
