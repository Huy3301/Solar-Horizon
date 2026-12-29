// The colour of the land around a thing, from the map of the world it stands on. Rocks of the same mesh are rusty on a
// rusty plain and dark on a dark one.
#include "res://shaders/lib/grade.gdshaderinc"

uniform samplerCube tex_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform mat3 anchor = mat3(1.0);       // body directions of render-space X, Y, Z
uniform vec3 mineral_hi = vec3(1.0);   // what lies open, and what gathers on slopes and in hollows: see terrain_rock.gdshader
uniform vec3 mineral_lo = vec3(1.0);

vec3 land_colour(vec3 wp) {
	return grade_albedo(textureLod(tex_albedo, anchor * normalize(wp - sh_center), 0.0).rgb);
}
