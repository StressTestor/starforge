// Independent star fields, atmospheric light and periodic meteor trails.
let skyShader = #"""
    float band(float x, float a, float b, float w) {
        return smoothstep(a - w, a + w, x) * (1. - smoothstep(b - w, b + w, x));
    }
    float3 spark(float2 d, float3 rgb, float sz) {
        float2 q = d / sz;
        float r = length(q);
        float core = 6. * gau(r) + .67 * gau(r * .21) + .112 * gau(r * .049) + .02 * gau(r * .016);
        float rays = 0.;
        for (int i = 0; i < 3; i++) {
            float2 uv = turn(.11 + float(i) * 1.0472) * q;
            rays += gau(uv.y * 2.3) * exp(-abs(uv.x) * .063);
        }
        return rgb * (core + .84 * rays) + float3(1.) * gau(r * .82) * 2.;
    }
    float2 flow(float2 q, float s) {
        float u = fb(q + float2(s, 15.4));
        float v = fb(q - float2(12., s) + float2(2., 1.) * u);
        return float2(u, v) - .5;
    }
    float3 firmament(float2 p, float index) {
        float originalSeed = seed;

        seed = originalSeed + index * 97.82 + sceneID * 7.12;
        float2 u = turn(-.17 - .35 * sin(seed * 1.6)) * p + float2(seed * .11, seed * .37);
        float2 v = turn(.37 + .68 * cos(seed * .26)) * p;
        float2 warp = flow(u * 1.5, seed);
        float d = fb(4. * u + warp * 3.4);
        float fine = fb(u * 13. + float2(d, warp.y) * 3.2);
        float reach = gau((v.y - .29 + warp.x * 1.3 + .5 * (d - .5)) * (2.3 - .14 * index));
        float dust = fb(15. * u + warp * 4. + fine * 4.);
        float fog = pow(max(.001, .55 * d + .55 * fine + .29 * dust - .4), 2.65) * reach;
        float3 color = float3(.0013, .003, .008);
        color += .42 * originalSky(p, float3(.19, .35, .68));
        color += stars(p, 160., .13) * .15 + stars(p, 41., .13) * .51 + stars(p, 13., .09) * 1.15;
        float3 cloud = mix(float3(.081, .20, .46), float3(.43, .12, .066), smoothstep(.35, .68, dust));
        float3 rich =
            mix(float3(.13, .36, .92), float3(1., .18, .116), smoothstep(.38, .62, dust - .35 * warp.x));
        float density = mix(.45, 1.67, index);
        color += mix(cloud, rich, index) * fog * density;
        color += float3(.38, .55, 1.) * (.09 + .51 * index) * reach * pow(max(.0, fine * 2. - .46), 3.) * .13;
        color *= 1. - .76 * reach * smoothstep(.44, .82, dust - d * .24 + .01);
        color += stars(p + 38., 112., .41) * reach * (.065 + .14 * index);
        for (int i = 0; i < 7; i++) {
            float3 z = hashField(float2(seed + .45, float(i)));
            float2 w = p - (z.xy - .5) * float2(3.68, 2.09);
            float3 c = mix(float3(.33, .55, .91), float3(1., .7, .44), z.z);
            color += spark(w, c, .0018 + .0024 * z.z) * (.21 + .44 * z.x) * (.84 + .16 * cos(phase + float(i)));
        }
        seed = originalSeed;
        return color;
    }
    float3 smallWorld(float3 c, float2 p, float radius, float3 light, float3 hue, float id) {
        float2 q = p / radius;
        float r = length(q);
        float3 z = float3(q, sqrt(max(0., 1. - r * r)));
        float sun = sat(dot(z, light));
        float grains = .28 + fb(4.8 * q + id) * .65 + .29 * fb(21. * q + id);
        float3 layer = hue * (grains * pow(sun, .85) * 1.67 + .008) + float3(.004, .008, .019);
        float3 g = hue * max(0., .4 + dot(float3(q, 0.), light)) * gau((r - 1.) * 20.) * .44;
        float aa = .0016 / radius;
        return mix(layer, c, smoothstep(1. - aa, 1. + aa, r)) + g * 1.33;
    }
    // A ribbon of lights projected along a warped magnetic curtain.
    float3 polarLights(float2 p) {
        float2 v = turn(.28 + .16 * sin(seed)) * p;
        float2 drift = float2(cos(phase), sin(phase));
        float3 col = float3(0.);
        for (int i = 0; i < 3; i++) {
            float layer = float(i);
            float x = v.x + .25 * v.y + .09 * sin(3. * v.y + phase + layer);
            float2 u = float2(x * 1.4 + seed, 5.9 * layer);
            float ridge = .21 + .17 * layer + .15 * sin(x * 3.1 + .33 * layer + .27 * drift.x) +
                          .64 * (fb(u + .28 * drift) - .54);
            float streak = fb(float2(114. * x, v.y + seed + layer) + 2.4 * drift);
            float folds = fb(u * 8. + drift * .54);
            float y = v.y - ridge;
            float rays = smoothstep(-.05, .05, y) * exp(-max(0., y) * 5.);
            float3 hue =
                mix(float3(.04, .94, .65), float3(.54, .15, 1.), smoothstep(.015, .21, y + layer * .04));
            float strength = (.08 + .89 * streak * streak) * (.11 + 1.42 * folds * folds);
            col += hue * (.24 * gau(y * 22.) + rays) * strength;
        }
        return col;
    }

    // A dusty stellar lane with two populations of fine stars and a dark central rift.
    float3 starRiver(float2 p) {
        float2 v = turn(-.63 + .19 * sin(seed)) * p + float2(seed, .28);
        float2 w = flow(2.2 * v, seed);
        float dust = fb(9. * v + w * 3.8);
        float grit = fb(v * 31. + w * 5. + dust);
        float d = v.y + w.x * .51 + .31 * (dust - .5);
        float lane = gau(d * 3.4) + .19 * gau(d * 1.36);
        float rip = 1. - .94 * gau((d + .04 + .19 * (grit - .5)) * 14.);
        float3 haze = mix(float3(.182, .31, .72), float3(1., .65, .34), smoothstep(.31, .61, dust));
        float3 points = stars(v, 128., .86) * .86 + stars(v, 75., .44) * 1.4;
        return (points + haze * sq(max(.0, .93 * grit + .51 * dust - .39)) * .94) * lane * rip;
    }

    // The endpoints are dark before time wraps. Launch timing belongs to the sky.
    float3 meteorShower(float2 p) {
        float3 col = float3(0.);
        for (int i = 0; i < 7; i++) {
            float3 rnd = hashField(float2(seed + .451, float(i) + 7.));
            float t = fract(phase / TAU + (float(i) + .5) / 7.);
            float live = smoothstep(.0, .052, t) * (1. - smoothstep(.13, .235, t));
            float2 v = turn(-.57 + .22 * rnd.y) * (p - (rnd.xy - .5) * float2(3.54, 1.77));
            float x = v.x + (t - .11) * (4.5 + 2.7 * rnd.z);
            float s = .002 + .002 * rnd.z;
            float trail = smoothstep(-s, .002, x) * exp(-max(.0, x) * (5. + 6. * rnd.x));
            float body = gau(length(float2(x, v.y)) / (1.7 * s));
            float3 ice = mix(float3(.41, .69, 1.), float3(1., .53, .26), rnd.z);
            col += live * (float3(3.) * body + ice * (2.1 * gau(v.y / s) + .21 * gau(v.y * 71.)) * trail);
        }
        return col;
    }

    // Restore the subject stream before computing the foreground.
    float3 sky(float2 p, float3 hue) {
        float previous = seed;
        seed = skySeed;
        float3 c;
        if (skyStyle == 0.) {
            c = sceneID >= 4. ? firmament(p, 0.) : originalSky(p, hue);
        } else if (skyStyle == 1.) {
            c = firmament(p, 1.);
        } else {
            c = originalSky(p, hue) * .59;
            c += skyStyle == 2. ? polarLights(p) : starRiver(p);
        }
        if (meteors > .5) c += meteorShower(p);
        seed = previous;
        return c;
    }
"""#
