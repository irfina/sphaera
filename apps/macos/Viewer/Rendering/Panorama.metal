#include <metal_stdlib>
using namespace metal;

// Implements shared/spec/projection.md. Section numbers below refer to it.
// Must match `PanoramaUniforms` in MetalPanoramaRenderer.swift field for field (96 bytes).
struct PanoramaUniforms {
    float yaw;            // radians
    float pitch;          // radians
    float tanH;           // tan(fov / 2), fov horizontal
    float tanV;           // tanH · h / w
    float2 viewSize;      // pixels
    float2 imageSize;     // pixels of the uploaded image
    float4 crop;          // §6 lonMin, lonSpan, latMax, latSpan, radians; the whole sphere for `full`
    float4 background;    // §10, linear RGB
    uint mode;            // 0 panorama (§1–§6), 1 flat (§9)
    uint wraps;           // 1 when lonSpan = 360°: repeat on u
    uint cols;            // §8 tile grid; 0 for a single texture
    uint rows;
    float tileInterior;   // §8 S
    float tileOverlap;    // §8 TILE_OVERLAP
};

constant uint MODE_FLAT = 1;
// Must match `MetalPanoramaRenderer.maxTiles`.
constant uint MAX_TILES = 16;
// §5 POLE_ANISOTROPY. Must match `MetalPanoramaRenderer.poleAnisotropy`.
constant float POLE_ANISOTROPY = 16;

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

struct CropMapped {
    float2 uv;        // §6 (u_c, v_c) in the photo
    float uShifted;   // u_c measured from half a turn away, for the §5 seam fix
    bool inside;
};

// §6: (λ, φ) → position in the photo's crop area. For the whole sphere this is §1.
static CropMapped cropMap(float longitude, float latitude, constant PanoramaUniforms &p) {
    const float turn = 2 * M_PI_F;
    float offset = longitude - p.crop.x;
    offset -= turn * floor(offset / turn);                      // [0, 2π)
    float shifted = offset - turn * floor(offset / turn + 0.5f); // [−π, π)
    CropMapped out;
    out.uv = float2(offset / p.crop.y, (p.crop.z - latitude) / p.crop.w);
    out.uShifted = shifted / p.crop.y;
    out.inside = out.uv.x <= 1 && out.uv.y >= 0 && out.uv.y <= 1;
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

// Samples the uploaded image at `uv` (top-left origin) with explicit gradients in uv units.
// A single texture uses the sampler chosen by the caller; tiles follow §8.
static half4 sampleImage(float2 uv, float2 dx, float2 dy, constant PanoramaUniforms &p,
                         array<texture2d<half>, MAX_TILES> tiles, sampler single, sampler tileSampler) {
    if (p.cols == 0) {
        return tiles[0].sample(single, uv, gradient2d(dx, dy));
    }
    float2 px = uv * p.imageSize;
    uint c = min(uint(max(floor(px.x / p.tileInterior), 0.0f)), p.cols - 1);
    uint r = min(uint(max(floor(px.y / p.tileInterior), 0.0f)), p.rows - 1);
    texture2d<half> tile = tiles[r * p.cols + c];
    float2 tileSize = float2(tile.get_width(), tile.get_height());
    float2 local = px - float2(c, r) * p.tileInterior + p.tileOverlap;
    float2 scale = p.imageSize / tileSize;
    return tile.sample(tileSampler, local / tileSize, gradient2d(dx * scale, dy * scale));
}

fragment half4 panoramaFragment(VertexOut in [[stage_in]],
                                constant PanoramaUniforms &p [[buffer(0)]],
                                array<texture2d<half>, MAX_TILES> tiles [[texture(0)]],
                                sampler wrapSampler [[sampler(0)]],
                                sampler clampSampler [[sampler(1)]],
                                sampler tileSampler [[sampler(2)]]) {
    float2 uv;
    float2 dx, dy;
    bool inside;
    // `mode` is uniform, so the derivatives below are taken in uniform control flow.
    if (p.mode == MODE_FLAT) {
        // §9: fitted, up or down, centred. [[position]] is the pixel centre, y down.
        float s = min(p.viewSize.x / p.imageSize.x, p.viewSize.y / p.imageSize.y);
        float2 size = p.imageSize * s;
        uv = (in.position.xy - (p.viewSize - size) * 0.5f) / size;
        inside = all(uv >= 0) && all(uv <= 1);
        dx = dfdx(uv);
        dy = dfdy(uv);
    } else {
        // §4 wants y up.
        float2 ndc = float2(in.position.x / p.viewSize.x * 2 - 1,
                            1 - in.position.y / p.viewSize.y * 2);
        Projected projected = project(ndc, p);
        CropMapped mapped = cropMap(projected.longitude, projected.latitude, p);
        uv = mapped.uv;
        inside = mapped.inside;
        // §5 seam fix: u jumps by a whole span where the longitude offset wraps (the seam of
        // a full panorama, or the gap edge of a partial one). Keep whichever of u and u
        // measured half a turn away changes less, so those pixels don't pick the smallest mip.
        float2 du = float2(dfdx(uv.x), dfdy(uv.x));
        float2 duShifted = float2(dfdx(mapped.uShifted), dfdy(mapped.uShifted));
        if (dot(duShifted, duShifted) < dot(du, du)) {
            du = duShifted;
        }
        float2 dv = float2(dfdx(uv.y), dfdy(uv.y));
        // §5 poles: near the zenith and nadir u changes far faster than v. Shorten the u
        // footprint to POLE_ANISOTROPY × the v footprint, so the anisotropic sampler picks the
        // mip level from v instead of blurring the cap.
        float su = length(du) * p.imageSize.x;
        float sv = length(dv) * p.imageSize.y;
        if (su > POLE_ANISOTROPY * sv) {
            du *= POLE_ANISOTROPY * sv / su;
        }
        dx = float2(du.x, dv.x);
        dy = float2(du.y, dv.y);
    }
    if (!inside) {
        return half4(half3(p.background.rgb), 1);  // §6, §9: no blending at the edge
    }
    sampler single = p.wraps != 0 ? wrapSampler : clampSampler;
    half4 colour = sampleImage(uv, dx, dy, p, tiles, single, tileSampler);
    return half4(colour.rgb, 1);
}

// Test hook: evaluates the projection at given NDC points, so projection.json can be checked
// on the GPU with the same code the fragment shader runs. Output per point: (λ°, φ°, u, v) with
// §1's u and v, then (u_c, v_c, inside, 0) with §6's crop mapping.
kernel void projectPoints(constant PanoramaUniforms &p [[buffer(0)]],
                          device const float2 *ndc [[buffer(1)]],
                          device float4 *result [[buffer(2)]],
                          uint i [[thread_position_in_grid]]) {
    Projected out = project(ndc[i], p);
    CropMapped mapped = cropMap(out.longitude, out.latitude, p);
    result[2 * i] = float4(out.longitude * 180 / M_PI_F, out.latitude * 180 / M_PI_F, out.uv);
    result[2 * i + 1] = float4(mapped.uv, mapped.inside ? 1 : 0, 0);
}
