shader_type spatial;
render_mode ambient_light_disabled, cull_back;
// The astronaut going aboard or stepping out. Leaving out pixels costs a phone some of its tricks, so the rest of the time
// it is the other one.
#define COMES_AND_GOES
#include "res://shaders/lib/hero.gdshaderinc"
