// The inner shadow, near disk and folded image share the original lens model.
let diskShader = #"""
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
        // Each row changes only the accretion flow and its surrounding light.
        // Columns are projected thickness, glow level, warp amplitude and jet luminosity.
        const float4 choices[6] = {float4(.114 + .046 * sin(seed), 1., 0., 0.),
                                   float4(.042, .70, 0., 0.),
                                   float4(.475, .63, 0., 0.),
                                   float4(.099, .11, .001, 0.),
                                   float4(.185, .63, .228, 0.),
                                   float4(.084, .815, .008, 1.)};
        const int choice = clamp(int(form), 0, 5);
        float4 m = choices[choice];
        float slit = m.x * (1. + .76 * amount);
        float warp = m.z * sin(2.31 * abs(p.x) + f + .44) * smoothstep(.12, 1.76, abs(p.x)) *
                     (1. + .68 * sin(1.75 * p.x + f));
        float2 plane = float2(p.x, p.y - warp);
        float strength = m.y;

        bool quiet = choice == 3;
        bool broad = choice == 2;
        bool twist = choice == 4;
        float dop = .77 - .41 * h.x;
        float2 s = float2(plane.x, plane.y / slit);
        float u = length(s) + .00001;
        float aa = atan2(s.y, s.x);
        float radial = smoothstep(.58, .86, u) * exp(-max(0., u - .93) * 1.75);
        float texture1 = plasma(u, aa, f + warp * 5.);
        if (broad || twist || quiet) {
            float2 normal = normalize(s + 1e-6);
            float2 spin = turn(f + 2.78 * log(max(.01, u))) * normal;
            float swirl = fb(spin * 2.4 + float2(u * 8., .29 * u));
            float grit = fb(spin * 14.3 + u * 37. + swirl * 2.2 + seed + 14.);
            float spiral = .5 + .5 * cos(2. * aa + 13. * log(max(u, .03)) + 2. * f + 2.3 * swirl);
            float clumps = pow(max(.01, 1.33 * swirl + .72 * grit - .455), 3.1);
            if (broad) {
                texture1 = texture1 * .39 + clumps * (.77 + .51 * spiral) + .19 * spiral;
                radial *= 1. - .81 * gau((u - 1.285) * 29.);
                radial *= 1. - .55 * gau((u - 1.36) * 51.);
            }
            if (twist) texture1 *= .12 + clumps * 1.87 + .33 * spiral;
            if (quiet) texture1 *= .13 + 2. * pow(grit, 4.);
        }
        texture1 *= strength;
        float front =
            1. - (choice == 0 ? smoothstep(-.05, .06, p.y) : smoothstep(-.25 * slit, .23 * slit, plane.y));
        float visible = mix(choice == 0 ? smoothstep(.21, .69, d) : smoothstep(-.014, .58, d), 1., front);
        float l = radial * texture1 * visible * (.94 - .45 * cos(aa));
        float above = max(0., h.y);
        float below = max(0., -h.y);
        float k = .075 + .11 * above + .012 * below;
        float b = d / k + .38;
        float top = smoothstep(-.06, .32, h.y);
        float bottom = smoothstep(.0, .25, -h.y);
        float e = plasma(max(.001, b), -a, f);
        float fold = smoothstep(.44, .80, b) * exp(-max(.0, b - .92) * 1.75) * e;
        fold *= dop * (1.22 * top + .44 * bottom) * strength;
        if (quiet) fold *= .24;
        if (twist) fold *= .18 + 3.05 * pow(fb(7. * h + float2(b * 12., seed)), 3.);
        if (broad) fold *= .39;
        float inter = exp(-abs(d) * 11.) * limb;
        float halo = gau((r - R - .005) * 4.6) * .36 + .13 * gau((r - R) * 2.2);
        float photon = (gau(d * 191.) * 2.05 + gau(d * 60.) * .45 + gau(d * 24.) * .28) *
                       (.76 + .43 * above + .3 * sin(3. * a + .7));
        float shine = gau(plane.y / ((choice == 0 ? .29 : .097 + 1.04 * slit) + .07 * abs(p.x))) *
                      (.5 + .45 * qval(p)) * (.42 + .58 * front) * (.25 + .75 * limb);
        float dust = (.165 * shine + .16 * gau(p.y * 2.) * smoothstep(.18, .73, r)) * (1.14 - .72 * h.x);
        float scatter = (halo * (.04 + .45 * inter) + dust * mix(.7, .90, limb)) * strength;
        col *= 1. - .55 * sat(radial * visible + fold);
        float hot = l * 2.28 + fold * 1.6 + photon * dop + .42 * inter * dop * strength;
        if (quiet) {
            float2 point = turn(f) * h;
            float wisps = fb(point * 4.1 + float2(r * 16., r * 7.));
            float knots = fb(point * 15.2 + float2(r * 64., r * 24.) + 3.6 * wisps);
            float tongues = pow(sat(wisps * .75 + knots * .69 - .19), 4.5);
            hot += tongues * limb * gau(d * 7.3) * 6.61;
            hot += gau(d * 12.) * limb * .23;
            hot += gau((d - .067 - .041 * wisps) * 79.) * tongues * .79;
        }
        col += fire(hot) + tint * (scatter * 2.35 * flare + .036 * halo);
        float blaze = exp(-length((p + float2(.59, .015)) * float2(2., 3.5)) * 1.75);
        col += fire(2.35 * blaze * flare * strength) * (.2 + .8 * limb);
        if (choice == 5) {
            float2 plume = turn(.014 * sin(phase)) * p;
            float dist = abs(plume.y);
            float x = plume.x + .006 * plume.y * sin(16. * dist - 2. * phase);
            float T = x / (.002 + dist * .036);
            float rays = fb(float2(T * 3., dist * 19.) + float2(cos(phase), sin(phase)));
            float fog = fb(float2(x * 35., dist * 11.) + rays * 3.);
            float beam =
                (.49 + .82 * sq(rays) + .41 * cos(dist * 33. - 2. * f)) * gau(T) * 2.87 + 3.42 * gau(T * 4.);
            float sheath = (.21 + .48 * fog) * gau(T * .28) + .069 * gau(T * .098);
            col += (farTint * (beam + sheath) + fire(.48 * beam + .24 * sheath)) * limb *
                   exp(-max(0., dist - R) * 1.71);
            col += farTint * (2.2 * gau((dist - R - .025) * 12.) * gau(x * 13.)) * limb;
        }
        col += tint * .035 * gau(p.x * 4.) * smoothstep(.42, .84, r);
        col *= mix(.035 + .50 * sat(l), 1.,
                   smoothstep(-.11, .002, d) + sat(l * 1.6) * (1. - smoothstep(-.11, .002, d)));
        return col;
    }
"""#
