#pragma once

#include <array>
#include <cstdint>
#include <color/mosaic.h>

namespace cvl
{
/// For the kernels: 2 bits for each colour, 12 colours in each number.
inline std::array<uint32_t, 3> xtransTable(const color::MosaicInfo & mosaic)
{
    std::array<uint32_t, 3> table{};
    for (size_t i = 0; i < mosaic.xtrans.size(); ++i)
        table[i / 12] |= uint32_t(mosaic.xtrans[i]) << (2 * (i % 12));
    return table;
}
}
