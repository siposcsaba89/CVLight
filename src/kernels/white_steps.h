// Red and orange go to white over yellow, because white light added to them gives pink. This is the share of that way for a colour
// above white. Nearly neutral colours, such as the sky around the sun, have none.
__attribute__((always_inline))
inline float warmShare(const float3 colour, const float highest)
{
    const float lowest = min(colour.x, min(colour.y, colour.z));
    return smoothstep(-0.1f, 0.1f, (colour.y - colour.z) / highest) * smoothstep(-0.2f, 0.0f, (colour.x - colour.y) / highest) *
        smoothstep(0.4f, 0.8f, 1.0f - lowest / highest);
}
