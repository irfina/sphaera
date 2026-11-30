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
// §5 POLE_SAMPLES.
constant int POLE_SAMPLES = 16;
struct Projected {
    float3 ray;       // §4, unit length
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
    out.ray = ray;
    out.longitude = precise::atan2(ray.x, -ray.z);
    out.latitude = precise::asin(clamp(ray.y, -1.0f, 1.0f));
    out.uv = float2(fract(0.5f + out.longitude / (2 * M_PI_F)),
                    0.5f - out.latitude / M_PI_F);
    return out;
}

struct CropMapped {
    float2 uv;        // §6 (u_c, v_c) in the photo
    bool inside;
};

// §6: (λ, φ) → position in the photo's crop area. For the whole sphere this is §1.
static CropMapped cropMap(float longitude, float latitude, constant PanoramaUniforms &p) {
    const float turn = 2 * M_PI_F;
    float offset = longitude - p.crop.x;
    offset -= turn * floor(offset / turn);                      // [0, 2π)
    CropMapped out;
    out.uv = float2(offset / p.crop.y, (p.crop.z - latitude) / p.crop.w);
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
    int samples = 1;     // §5 pole samples, one per equal share of `spread` along u
    float spread = 0;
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
        // §5 sampling gradients: the ray's screen-space change in the east/north frame, not
        // dfdx(uv), which jumps at the seam and blows up near the poles. Each sample's eastward
        // density stops at max(ρ_u, ρ_v), so its mip level follows the photo's resolution.
        float lon = projected.longitude, lat = projected.latitude;
        float3 east = float3(cos(lon), 0, sin(lon));
        float3 north = float3(-sin(lat) * sin(lon), cos(lat), sin(lat) * cos(lon));
        float3 rx = dfdx(projected.ray), ry = dfdy(projected.ray);
        float rhoU = p.imageSize.x / p.crop.y;
        float rhoV = p.imageSize.y / p.crop.w;
        float rhoT = rhoU / max(cos(lat), 1e-5f);
        float rhoE = rhoU / max(cos(lat), rhoU / max(rhoU, rhoV));
        // §5 pole samples: eastwards the pixel covers rhoT / rhoE times what one sample may.
        // Each sample filters its own share of the pixel, never at more than rhoE.
        samples = min(int(ceil(rhoT / rhoE - 0.01f)), POLE_SAMPLES);
        float rhoS = min(rhoT / float(samples), rhoE);
        float eastScale = rhoS / p.imageSize.x, northScale = -rhoV / p.imageSize.y;
        dx = float2(dot(rx, east) * eastScale, dot(rx, north) * northScale);
        dy = float2(dot(ry, east) * eastScale, dot(ry, north) * northScale);
        spread = (abs(dot(rx, east)) + abs(dot(ry, east))) * rhoT / p.imageSize.x;
    }
    if (!inside) {
        return half4(half3(p.background.rgb), 1);  // §6, §9: no blending at the edge
    }
    sampler single = p.wraps != 0 ? wrapSampler : clampSampler;
    if (samples <= 1) {
        return half4(sampleImage(uv, dx, dy, p, tiles, single, tileSampler).rgb, 1);
    }
    float3 sum = 0;
    for (int i = 0; i < samples; i++) {
        float2 at = float2(uv.x + spread * ((float(i) + 0.5f) / float(samples) - 0.5f), uv.y);
        sum += float3(sampleImage(at, dx, dy, p, tiles, single, tileSampler).rgb);
    }
    return half4(half3(sum / float(samples)), 1);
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
