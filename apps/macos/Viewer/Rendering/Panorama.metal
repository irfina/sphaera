#include <metal_stdlib>
using namespace metal;

// Implements shared/spec/projection.md. Section numbers below refer to it.
// Must match `PanoramaUniforms` in MetalPanoramaRenderer.swift field for field.
struct PanoramaUniforms {
    float yaw;        // radians
    float pitch;      // radians
    float tanH;       // tan(fov / 2), fov horizontal
    float tanV;       // tanH · h / w
    float2 viewSize;  // pixels
};

struct Projected {
    float longitude;  // radians, [−π, π]
    float latitude;   // radians, [−π/2, π/2]
    float2 uv;        // §1, top-left origin
};

// §3 basis, §4 ray, §2 inverse, §1 texture coordinates.
// precise:: keeps the angles within the fixture tolerances under fast math.
static Projected project(float2 ndc, constant PanoramaUniforms &p) {
    float sy = precise::sin(p.yaw), cy = precise::cos(p.yaw);
    float sp = precise::sin(p.pitch), cp = precise::cos(p.pitch);
    float3 f = float3(cp * sy, sp, -cp * cy);
    float3 r = float3(cy, 0, sy);
    float3 u = float3(-sp * sy, cp, sp * cy);

    float3 ray = normalize(f + ndc.x * p.tanH * r + ndc.y * p.tanV * u);

    Projected out;
    out.longitude = precise::atan2(ray.x, -ray.z);
    out.latitude = precise::asin(clamp(ray.y, -1.0f, 1.0f));
    out.uv = float2(fract(0.5f + out.longitude / (2 * M_PI_F)),
                    0.5f - out.latitude / M_PI_F);
    return out;
}

struct VertexOut {
    float4 position [[position]];
};

// §5: one triangle that covers the whole screen; no sphere mesh.
vertex VertexOut panoramaVertex(uint vid [[vertex_id]]) {
    float2 corner = float2((vid << 1) & 2, vid & 2);  // (0,0), (2,0), (0,2)
    VertexOut out;
    out.position = float4(corner * 2 - 1, 0, 1);
    return out;
}

fragment half4 panoramaFragment(VertexOut in [[stage_in]],
                                constant PanoramaUniforms &p [[buffer(0)]],
                                texture2d<half> image [[texture(0)]],
                                sampler s [[sampler(0)]]) {
    // [[position]] is the pixel centre, y down; §4 wants y up.
    float2 ndc = float2(in.position.x / p.viewSize.x * 2 - 1,
                        1 - in.position.y / p.viewSize.y * 2);
    float2 uv = project(ndc, p).uv;

    // §5 seam fix: u jumps from ~1 to ~0 across λ = ±180°. Take the derivatives of u and of
    // u shifted by half a turn, and keep the smaller pair, so the seam pixels don't pick the
    // smallest mip level.
    float uShifted = fract(uv.x + 0.5f) - 0.5f;
    float2 du = float2(dfdx(uv.x), dfdy(uv.x));
    float2 duShifted = float2(dfdx(uShifted), dfdy(uShifted));
    if (dot(duShifted, duShifted) < dot(du, du)) {
        du = duShifted;
    }
    float2 dv = float2(dfdx(uv.y), dfdy(uv.y));
    half4 colour = image.sample(s, uv, gradient2d(float2(du.x, dv.x), float2(du.y, dv.y)));
    return half4(colour.rgb, 1);
}

// Test hook: evaluates the projection at given NDC points, so projection.json can be checked
// on the GPU with the same code the fragment shader runs. Output: (λ°, φ°, u, v).
kernel void projectPoints(constant PanoramaUniforms &p [[buffer(0)]],
                          device const float2 *ndc [[buffer(1)]],
                          device float4 *result [[buffer(2)]],
                          uint i [[thread_position_in_grid]]) {
    Projected out = project(ndc[i], p);
    result[i] = float4(out.longitude * 180 / M_PI_F, out.latitude * 180 / M_PI_F, out.uv);
}
