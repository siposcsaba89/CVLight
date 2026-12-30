// The numbers of a picture with 8 bits. A little noise before the rounding, the same for all channels, hides the steps in a smooth sky. It is less than
// half a step, so numbers that are exact in 8 bits stay as they are, and a rounded picture can be rounded again.
#define DITHER 0.5f
__attribute__((always_inline))
inline float3 roundedTo8Bits(const float3 colour, const int2 place)
{
    uint number = ((uint)place.x + (uint)place.y * 65537u) * 747796405u + 2891336453u;
    number = ((number >> ((number >> 28) + 4u)) ^ number) * 277803737u;
    number = (number >> 22) ^ number;
    const float noise = ((float)(number >> 16) / 65535.0f - 0.5f) * DITHER;
    return clamp(rint(colour * 255.0f + noise), 0.0f, 255.0f);
}
