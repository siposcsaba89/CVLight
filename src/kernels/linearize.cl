

kernel
void linearize(read_only image2d_t img,write_only image2d_t img_out, float black_level, float scale, 
        int x, int y, 
        int w, int h)
{
    int i = get_global_id(0) + x;
    int j = get_global_id(1) + y;
    if (i < x + w && j < y + h)
    {
        float clr = read_imagef(img, (int2)(i, j)).x * scale - black_level;
        write_imagef(img_out, (int2)(i - x, j - y), clamp(clr, 0.0f, 1.0f));
    }
    
}