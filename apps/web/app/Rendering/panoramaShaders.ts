// GLSL ES 3.00 port of apps/macos/Viewer/Rendering/Panorama.metal (shared/spec/projection.md;
// section numbers below refer to it, §11 for what WebGL2 does differently). Flat photos (§9)
// and tiles (§8) are phase-04 (US-06, US-08); everything else follows the Metal shader line
// for line, including the crop mapping (§6), so partial panoramas need only their uniforms.

/** §5: one triangle that covers the whole screen; no sphere mesh. */
export const fullScreenVertex = `#version 300 es
void main() {
  vec2 corner = vec2(float((gl_VertexID << 1) & 2), float(gl_VertexID & 2));  // (0,0), (2,0), (0,2)
  gl_Position = vec4(corner * 2.0 - 1.0, 0.0, 1.0);
}
`;

/** Shared by the fragment shader and the projection test hook, so the hook checks the same code. */
const projection = `
precision highp float;
precision highp int;

const float PI = 3.14159265358979;

uniform float u_yaw;        // radians
uniform float u_pitch;      // radians
uniform float u_tanH;       // tan(fov / 2), fov horizontal
uniform float u_tanV;       // tanH · h / w
uniform vec2 u_viewSize;    // pixels
uniform vec4 u_crop;        // §6 lonMin, lonSpan, latMax, latSpan, radians; the whole sphere for a full panorama

struct Projected {
  vec3 ray;         // §4, unit length
  float longitude;  // radians, [−π, π]
  float latitude;   // radians, [−π/2, π/2]
  vec2 uv;          // §1, top-left origin
};

// §3 basis, §4 ray, §2 inverse, §1 texture coordinates.
Projected project(vec2 ndc) {
  float sy = sin(u_yaw), cy = cos(u_yaw);
  float sp = sin(u_pitch), cp = cos(u_pitch);
  vec3 f = vec3(cp * sy, sp, -cp * cy);
  vec3 r = vec3(cy, 0.0, sy);
  vec3 u = vec3(-sp * sy, cp, sp * cy);

  vec3 ray = normalize(f + ndc.x * u_tanH * r + ndc.y * u_tanV * u);

  Projected p;
  p.ray = ray;
  p.longitude = atan(ray.x, -ray.z);
  p.latitude = asin(clamp(ray.y, -1.0, 1.0));
  p.uv = vec2(fract(0.5 + p.longitude / (2.0 * PI)), 0.5 - p.latitude / PI);
  return p;
}

// §6: (λ, φ) → position in the photo's crop area. For the whole sphere this is §1.
// Returns (u_c, v_c, inside).
vec3 cropMap(float longitude, float latitude) {
  const float turn = 2.0 * PI;
  float offset = longitude - u_crop.x;
  offset -= turn * floor(offset / turn);  // [0, 2π)
  vec2 uv = vec2(offset / u_crop.y, (u_crop.z - latitude) / u_crop.w);
  bool inside = uv.x <= 1.0 && uv.y >= 0.0 && uv.y <= 1.0;
  return vec3(uv, inside ? 1.0 : 0.0);
}

// §4: gl_FragCoord is the pixel centre with a bottom-left origin, so y needs no flip (§11).
vec2 fragmentNDC() {
  return gl_FragCoord.xy / u_viewSize * 2.0 - 1.0;
}
`;

export const panoramaFragment = `#version 300 es
${projection}
// §5 POLE_SAMPLES.
const int POLE_SAMPLES = 16;

uniform highp sampler2D u_image;  // SRGB8_ALPHA8: filtered in linear light (§11)
uniform vec2 u_imageSize;          // pixels of the uploaded image
uniform vec3 u_background;         // §10, already sRGB-encoded

out vec4 outColor;

// §11: the canvas framebuffer doesn't encode to sRGB, so the shader does (IEC 61966-2-1).
vec3 encodeSRGB(vec3 linear) {
  vec3 c = clamp(linear, 0.0, 1.0);
  vec3 low = c * 12.92;
  vec3 high = 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055;
  return mix(high, low, vec3(lessThanEqual(c, vec3(0.0031308))));
}

void main() {
  Projected projected = project(fragmentNDC());
  vec3 mapped = cropMap(projected.longitude, projected.latitude);
  vec2 uv = mapped.xy;

  // §5 sampling gradients: the ray's screen-space change in the east/north frame, not
  // dFdx(uv), which jumps at the seam and blows up near the poles. Each sample's eastward
  // density stops at max(ρ_u, ρ_v), so its mip level follows the photo's resolution.
  // Taken before any branch, in uniform control flow.
  vec3 rx = dFdx(projected.ray), ry = dFdy(projected.ray);
  float lon = projected.longitude, lat = projected.latitude;
  vec3 east = vec3(cos(lon), 0.0, sin(lon));
  vec3 north = vec3(-sin(lat) * sin(lon), cos(lat), sin(lat) * cos(lon));
  float rhoU = u_imageSize.x / u_crop.y;
  float rhoV = u_imageSize.y / u_crop.w;
  float rhoT = rhoU / max(cos(lat), 1e-5);
  float rhoE = rhoU / max(cos(lat), rhoU / max(rhoU, rhoV));
  // §5 pole samples: eastwards the pixel covers rhoT / rhoE times what one sample may.
  int samples = clamp(int(ceil(rhoT / rhoE - 0.01)), 1, POLE_SAMPLES);
  float rhoS = min(rhoT / float(samples), rhoE);
  float eastScale = rhoS / u_imageSize.x, northScale = -rhoV / u_imageSize.y;
  vec2 dx = vec2(dot(rx, east) * eastScale, dot(rx, north) * northScale);
  vec2 dy = vec2(dot(ry, east) * eastScale, dot(ry, north) * northScale);
  float spread = (abs(dot(rx, east)) + abs(dot(ry, east))) * rhoT / u_imageSize.x;

  if (mapped.z == 0.0) {
    outColor = vec4(u_background, 1.0);  // §6: no blending at the edge
    return;
  }
  vec3 sum = vec3(0.0);
  for (int i = 0; i < POLE_SAMPLES; i++) {
    if (i >= samples) break;
    vec2 at = vec2(uv.x + spread * ((float(i) + 0.5) / float(samples) - 0.5), uv.y);
    sum += textureGrad(u_image, at, dx, dy).rgb;
  }
  outColor = vec4(encodeSRGB(sum / float(samples)), 1.0);
}
`;

/** Test hook, the counterpart of the Metal `projectPoints` kernel: fragment x = 2i holds
 * (λ°, φ°, u, v) for point i with §1's u and v, x = 2i + 1 holds (u_c, v_c, inside, 0) with
 * §6's crop mapping. Rendered into an RGBA32F target one pixel high. */
export const projectPointsFragment = `#version 300 es
${projection}
const int MAX_POINTS = 64;
uniform vec2 u_points[MAX_POINTS];  // NDC
out vec4 outColor;

void main() {
  int x = int(gl_FragCoord.x);
  Projected p = project(u_points[x / 2]);
  if (x % 2 == 0) {
    outColor = vec4(degrees(p.longitude), degrees(p.latitude), p.uv);
  } else {
    outColor = vec4(cropMap(p.longitude, p.latitude), 0.0);
  }
}
`;

export const maxProjectedPoints = 64;
