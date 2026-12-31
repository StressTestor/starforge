// The interactive view and the offline writer compile exactly the same source.
// Keep this embedded so both standalone SwiftPM binaries and relocated bundles work.
let shaderSource = #"""
#include <metal_stdlib>
using namespace metal;

constant float TAU = 6.28318530718;
constexpr sampler filtered(coord::normalized, address::repeat, filter::linear, mip_filter::linear);

struct Inputs {
    float4 resolutionPhaseSeed;
    float4 camera;
    float4 tint;
    float4 sky;
    float4 framing;
    float2 divider;
};

vertex float4 fullScreen(uint id [[vertex_id]]) {
    return float4(id == 1 ? 3. : -1., id == 2 ? 3. : -1., 0., 1.);
}

struct Light {
    texture2d<float> noiseTex;
    float phase, seed, flare;
    float3 tint, farTint;

    float2x2 turn(float a) {
        float c = cos(a), s = sin(a);
        return float2x2(c, s, -s, c);
    }
    float sq(float a) { return a * a; }
    float gau(float a) { return exp(-a * a); }
    float sat(float a) { return clamp(a, 0., 1.); }
    float n(float2 p) { return noiseTex.sample(filtered, p / 512.).r; }
    float fb(float2 p) {
        float2x2 m = float2x2(1.62, 1.25, -1.25, 1.62);
        float f = .52 * n(p);
        p = m * p + 49.;
        f += .25 * n(p);
        p = m * p - 14.;
        f += .127 * n(p);
        p = m * p + 75.;
        f += .067 * n(p);
        p = m * p - 29.;
        f += .036 * n(p);
        return f;
    }
    float3 hashField(float2 p) {
        float3 p3 = fract(p.xyx * float3(.1031, .1030, .0973));
        p3 += dot(p3, p3.yxz + 33.33);
        return fract((p3.xxy + p3.yxx) * p3.zyx);
    }
    float3 stars(float2 p, float z, float pct) {
        float2 uv = p * z;
        float2 cell = floor(uv);
        float3 rnd = hashField(cell + seed);
        float2 d = fract(uv) - .5 - (rnd.xy - .5) * .82;
        float size = clamp(z * .0017, .014, .13);
        float r = length(d);
        float s = gau(r / size) + .12 * gau(r / (4. * size));
        if (z < 10.) {
            s += .31 * (gau(d.x / size * .95) * gau(d.y / (size * 7.)) +
                        gau(d.x / (size * 7.)) * gau(d.y / size * .95));
        }
        float lum = smoothstep(1. - pct, 1., rnd.z) * (.82 + .18 * cos(phase + rnd.x * TAU));
        return s * lum * mix(float3(.44, .66, 1.), float3(1., .77, .62), rnd.y);
    }
    // Seeded light sources keep their positions for the entire loop.
    float3 sky(float2 p, float3 hue) {
        p += float2(seed * .96, seed * .53);
        float c = fb(1.7 * p - 3.);
        float d = fb(6. * p + c * 3.);
        float dust = fb(18. * p + d * 4.);
        float mist = gau((p.y - seed * .53 + .51 * (p.x - seed * .96) + .92 * c - .20) * 1.35);
        float gas = pow(max(.0, .75 * c + .62 * d + .24 * dust - .48), 2.);
        float3 v = (.006 + gas * mist * 1.5) *
                   mix(float3(.047, .066, .138), hue * .20, smoothstep(.38, .82, dust));
        v += hue * (.018 + .21 * mist) * max(0., d - .39) * dust * gas * 3.;
        v += stars(p, 92., .12) * .46 + stars(p, 30., .105) * 1.3 + stars(p, 7.5, .052) * 2.45;
        return v;
    }
    float3 fire(float l) {
        l = max(0., l);
        return tint * l + mix(tint, float3(1.), .7) * l * l * .16 + float3(1., .88, .75) * l * l * l * .014;
    }
    // Use a periodic angular coordinate for both the near disk and its folded image.
    float plasma(float rad, float a, float t) {
        float r = max(rad, .07);
        float2 polar = float2(cos(a), sin(a));
        float2 orbit = turn(t) * polar;
        float l = log(r);
        float q = fb(orbit * 2.9 + float2(l * 14., l * 6.) + seed * 2.);
        float2 source = turn(l * 7.) * orbit;
        float braid = n(float2(r * 49. + q * 3.75, 10.) + source * .8);
        float wisp = n(float2(r * 165. + q * 6., 15.) + orbit * 3.);
        float ripples = fb(float2(r * 77. + q * 5., 75.) + source * 1.65);
        return .08 + pow(max(.0, .16 + .45 * q + .31 * braid + .37 * ripples + .14 * wisp), 3.1) * 2.85;
    }
    float qval(float2 p) { return fb(p * float2(3., 15.) + seed); }
    // Primary disk in inclined coordinates, secondary arcs in impact coordinates.
    float3 diskScene(float2 p) {
        float r = length(p) + .00001;
        float2 h = p / r;
        float R = .384 + .034 * sin(seed * 2.1);
        float d = r - R;
        float a = atan2(p.y, p.x);
        float limb = smoothstep(-.002, .002, d);
        float2 bg = (r - .29 / r) * h;
        float3 col = sky(mix(p, bg, .42), farTint) * limb;
        float f = phase;
        float slit = .114 + .046 * sin(seed);
        float dop = .77 - .41 * h.x;
        float2 s = float2(p.x, p.y / slit);
        float u = length(s) + .00001;
        float aa = atan2(s.y, s.x);
        float radial = smoothstep(.58, .86, u) * exp(-max(0., u - .93) * 1.75);
        float texture1 = plasma(u, aa, f);
        float front = 1. - smoothstep(-.05, .06, p.y);
        float visible = mix(smoothstep(.21, .69, d), 1., front);
        float l = radial * texture1 * visible * (.94 - .45 * cos(aa));
        float above = max(0., h.y);
        float below = max(0., -h.y);
        float k = .075 + .11 * above + .012 * below;
        float b = d / k + .38;
        float top = smoothstep(-.06, .32, h.y);
        float bottom = smoothstep(.0, .25, -h.y);
        float e = plasma(max(.001, b), -a, f);
        float fold = smoothstep(.44, .80, b) * exp(-max(.0, b - .92) * 1.75) * e;
        fold *= dop * (1.22 * top + .44 * bottom);
        float inter = exp(-abs(d) * 11.) * limb;
        float halo = gau((r - R - .005) * 4.6) * .36 + .13 * gau((r - R) * 2.2);
        float photon = (gau(d * 191.) * 2.05 + gau(d * 60.) * .45 + gau(d * 24.) * .28) *
                       (.76 + .43 * above + .3 * sin(3. * a + .7));
        float shine = gau(p.y / (.29 + .07 * abs(p.x))) * (.5 + .45 * qval(p)) * (.42 + .58 * front) *
                      (.25 + .75 * limb);
        float dust = (.165 * shine + .16 * gau(p.y * 2.) * smoothstep(.18, .73, r)) * (1.14 - .72 * h.x);
        float scatter = halo * (.04 + .45 * inter) + dust * mix(.7, .90, limb);
        col *= 1. - .55 * sat(radial * visible + fold);
        float hot = l * 2.28 + fold * 1.6 + photon * dop + .42 * inter * dop;
        col += fire(hot) + tint * (scatter * 2.35 * flare + .036 * halo);
        float blaze = exp(-length((p + float2(.59, .015)) * float2(2., 3.5)) * 1.75);
        col += fire(2.35 * blaze * flare) * (.2 + .8 * limb);
        col += tint * .035 * gau(p.x * 4.) * smoothstep(.42, .84, r);
        col *= mix(.035 + .50 * sat(l), 1.,
                   smoothstep(-.11, .002, d) + sat(l * 1.6) * (1. - smoothstep(-.11, .002, d)));
        return col;
    }
    float3 aurora(float2 v, float3 base, float3 hi) {
        float q = fb(v * 1.87 + seed);
        float a = fb(v * 4.63 + float2(q * 2.63, q * 4.09) + seed * 1.31);
        float b = fb(v * 9.5 + float2(a * 2., q * 5.) + seed);
        float t = fb(v * 23. + float2(b, q) * 7.);
        float e = pow(max(.01, q * .83 + a * .66 + b * .41 - .44), 2.4) * (.21 + t);
        float3 col = base * e * 1.2 + hi * pow(e, 2.3) * 1.84;
        col *= .18 + .82 * smoothstep(.17, .55, b);
        return col;
    }
    // A separate sky behind a refracting aperture and a small eclipsing moon.
    float3 mouthScene(float2 p) {
        float r = length(p) + .00001;
        float2 h = p / r;
        float a = atan2(h.y, h.x);
        float R = .603 + .014 * sin(phase);
        float d = r - R;
        float2 bg = (r - .25 / (.35 + r)) * h;
        float3 sky1 = sky(bg, farTint);
        float2 pos = turn(.46) * p;
        float3 mid = aurora(1.2 * bg + float2(.15, 0.), tint, farTint);
        float3 col = sky1 + mid * (.2 + .6 * gau(2. * pos.y));
        float q = fb(h * 6. + seed);
        float2 world = turn(.37 + sin(phase) * .04) * p * (1.15 + .25 * sq(r / R) + .42 * pow(r / R, 6.));
        world.y += .075 * sin(phase);
        float3 farSky = sky(world * .86, farTint) * 1.25;
        float2 v = world + float2(.08, .34);
        float3 other = aurora(v * 1.82, farTint * 1.28, float3(.89, .86, .85) * 2.);
        float b = gau(1.87 * (world.y + .18 - .28 * sin(world.x * 4. - .1)));
        float edge = gau((world.y + .12) * 4.9);
        float3 inside = farSky + other * (.12 + b * 1.62) + farTint * .47 * edge;
        float2 orbit = float2(.14, .01) + .036 * float2(cos(phase), sin(phase));
        float2 moon = world - orbit;
        float rm = length(moon);
        float3 surface = normalize(float3(moon, sqrt(max(0., .173 * .173 - rm * rm))));
        float moonlight = max(0., dot(surface, normalize(float3(-.3, -.9, -.55))));
        inside = mix(inside, farTint * (.007 + 1.5 * moonlight), 1. - smoothstep(.172, .175, rm));
        inside += farTint * gau((rm - .174) * 68.) * max(.0, -surface.y + .18) * .76;
        col = mix(inside, col, smoothstep(-.013, .008, d));
        float arc = d + .013 * (q - .5);
        float shine = .6 + .35 * cos(3. * a + 1.2 + phase) + q * .48;
        float ring = 2.65 * gau(arc * 185.) + .82 * gau(arc * 49.) + .27 * gau(arc * 15.);
        col += fire(ring * shine);
        col += tint * (.48 * gau(arc * 6.) + .17 * gau(arc * 2.7)) * (.34 + .67 * q) * flare;
        float bands = gau((d - .036) * 17.) * (.18 + .4 * n(float2(r * 213., q * 2.)));
        col += mix(farTint, tint, q) * bands;
        return col;
    }
    // Gather a structured source through an elliptical Einstein lens.
    float3 galaxyScene(float2 p) {
        float2 e = p * float2(.905, 1.125);
        float r = length(e) + .0001;
        float2 h = e / r;

        float d = r - .56;

        float2 beta = h * d;
        float3 col = sky(p - .25 * h, farTint) * 1.6;
        float theta = phase;
        // A slow source drift and three winding arms make one continuous orbit.
        // The foreground lens and sky remain fixed as the lensed arcs move.
        float2 lens = turn(.6) * beta + float2(.042, .016) + .007 * float2(cos(theta), sin(theta));
        float lr = length(lens * float2(1., 1.34));
        float b = atan2(lens.y, lens.x);
        float swirl = .55 + .45 * cos(3. * b + 16. * sqrt(lr + .01) + theta);
        float grain = fb(42. * lens + seed);
        float l = exp(-lr * 16.) * (.29 + .78 * swirl) * (.34 + 3.8 * grain * grain);
        float knots = fb(h * 9. + r * 38. + seed);
        float2 trail = turn(theta + .38 * log(r + .01)) * h;
        knots = knots * .70 + .30 * fb(trail * 7. + r * 25. + seed);
        l *= .37 + 2.8 * knots * knots;

        float filament = fb(trail * 4. + float2(d * 88., d * 142.) + knots * 1.83 + seed);
        float streak = gau(d * 29.) * pow(max(.0, 1.6 * filament - .28), 2.) * (.32 + .68 * swirl);
        col += fire(l * 2.28 + .75 * streak) + tint * (.16 + .27 * swirl) * gau(d * 5.) * flare;
        float coreR = length(p * float2(.91, 1.3));
        float dust = fb(p * 19. + seed);
        float nucleus = pow(.19 / (coreR + .059), 2.3) * (.48 + .87 * dust);
        col += farTint * nucleus * 1.3 + float3(.88, .87, .79) * gau(coreR * 13.) * 1.6;
        float coreAngle = atan2(p.y * 1.3, p.x * .91);
        float arms = cos(2. * coreAngle + 21. * sqrt(coreR + .012) - phase);
        float lanes = .5 + .5 * cos(4. * coreAngle + 44. * sqrt(coreR + .014) - phase * 2. + 5. * dust);
        float pathLight = pow(.5 + .5 * arms, 3.) * (.2 + .8 * lanes) * gau((coreR - .19) * 6.);
        col += farTint * (exp(-coreR * 2.6) * .21 + .31 * pathLight);
        for (int j = 0; j < 15; j++) {
            float z = float(j);
            float3 val = hashField(float2(z + seed, .83));
            float angle = val.x * TAU;
            float2 point = turn(angle) * p - float2(.84 + .9 * val.y, 0.);
            point = turn(z * 2.38) * point;
            float g = length(point * float2(1., 2.25));
            col += mix(farTint, tint, val.y) * exp(-g * (19. + 55. * val.z)) * (.34 + val.z * 1.73);
        }
        col += aurora(p * .83, farTint, tint) * .13;
        return col;
    }
    // Rotating spherical surface, magnetic field lines and opposing lighthouse beams.
    float3 pulsarScene(float2 p) {
        float r = length(p) + .0001;
        float2 h = p / r;
        float R = .307;
        float d = r - R;
        float2 bg = (r - .17 / (.58 + r)) * h;
        float3 col = sky(bg, farTint) * 1.45 + aurora(p * .85, farTint, tint) * .51;
        float t = phase;
        float2 k = turn(.153 * sin(t)) * p;
        float beam = gau(k.x / (.012 + abs(k.y) * .072)) + .2 * gau(k.x / (.055 + .21 * abs(k.y)));
        float shaft = gau(k.x / (.002 + abs(k.y) * .01));
        float pulses = .82 + .15 * cos(23. * abs(k.y) - t * 3.);
        float3 jets = fire((2.3 * shaft + 1.52 * beam) * pulses * exp(-abs(k.y) * 1.05));
        float2 normal = p / R;
        float z = sqrt(max(0., 1. - dot(normal, normal)));
        float lat = asin(clamp(normal.y, -1., 1.));
        float lon = atan2(normal.x, z) + t;
        float2 texCoord = float2(cos(lon) * cos(lat), sin(lon) * cos(lat));
        float blob = fb(3. * texCoord + float2(lat * 4., lat * 1.28) + seed);
        float gas = fb(12. * texCoord + lat * 14. + blob * 3.8);
        float hot = fb(42. * texCoord + lat * 38. + gas * 5.);
        float surface = .24 + 2.16 * pow(blob * gas * 2.1, 2.) + .76 * hot;
        float rim = 1. - z;
        float3 ball = fire(surface * (.64 + .62 * rim)) + .69 * farTint * hot;
        col = mix(ball, col + jets, smoothstep(-.002, .002, d));
        float arc = 0.;
        for (int i = 0; i < 6; i++) {
            float fi = float(i);
            float2 coords = turn(sin(t + fi) * .145 + .028 * fi) * p;
            float side = abs(coords.x) / r;
            float track = (.465 + fi * .1 + .047 * cos(t + fi)) * pow(side, 1.56);
            float delta = r - track;
            float field = fb(8. * p + fi * 17.);
            arc += gau(delta * 148.) * sq(field) * .96 + gau(delta * 31.) * .052;
        }
        col += farTint * arc * smoothstep(.29, .39, r);
        float flarefield = fb(h * 12. + d * 7. + seed);
        col += fire((1.75 * gau(d * 112.) + .67 * gau(d * 22.) + .29 * gau(d * 6.)) *
                    (.58 + .96 * flarefield));
        col += tint * (.60 * gau(d * 4.2) + .12 * gau(d * 1.6)) * flare;
        return col;
    }
};

// The live handle travels with the exact columns being presented. A separate
// overlay can get a display frame ahead of the Metal drawable during a wipe.
float3 liveDivider(float3 color, float2 point, float scale) {
    float aa = .65 / scale;
    float2 p = abs(point);
    float radius = length(p);
    color *= 1. - .25 * (1. - smoothstep(14., 24., radius));
    float line = .88 * (1. - smoothstep(.75-aa, .75+aa, p.x));
    float handle = 1. - smoothstep(16.-aa, 16.+aa, radius);
    color = mix(color, float3(1.), max(line, handle));
    float2 start = p - float2(3., 0.);
    float2 arm = float2(3.7, 3.7);
    float edge = length(start - arm * saturate(dot(start, arm) / dot(arm, arm)));
    return mix(color, float3(.06, .06, .07), 1. - smoothstep(.82-aa, .82+aa, edge));
}

fragment float4 drawScene(float4 position [[position]], constant Inputs &u [[buffer(0)]],
                          texture2d<float> field [[texture(0)]]) {
    float2 res = u.resolutionPhaseSeed.xy;
    float2 uv = (float2(position.x, res.y - position.y) * 2. - res) / res.y;
    Light light = {field,    u.resolutionPhaseSeed.z, u.resolutionPhaseSeed.w, u.camera.w, u.tint.xyz,
                   u.sky.xyz};
    float2 p = light.turn(-u.camera.x) * (uv - u.framing.xy) / u.camera.y;
    float3 c;
    switch (int(u.framing.z)) {
    case 1:
        c = light.pulsarScene(p);
        break;
    case 2:
        c = light.galaxyScene(p);
        break;
    case 3:
        c = light.mouthScene(p);
        break;
    default:
        c = light.diskScene(p);
    }
    c *= u.camera.z * (1.04 - .42 * smoothstep(.42, 2.03, length(uv)));
    c = 1. - exp(-c);
    c = pow(max(float3(0.), c), float3(.64));
    c += (field.sample(filtered, position.xy / 512.).r - .5) * .014;
    if (u.divider.y > 0. && abs(position.x - u.divider.x) < 25. * u.divider.y) {
        float2 point = (position.xy - float2(u.divider.x, res.y * .5)) / u.divider.y;
        c = liveDivider(c, point, u.divider.y);
    }
    return float4(c, 1.);
}
"""#
