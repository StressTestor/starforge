// Stellar surfaces, accretion streams, shock fronts and solar eclipses.
let stellarShader = #"""
    // A tidally distorted star feeds a rotating disk.
    float3 pyre(float x) {
        x = max(0., x);
        return x * (float3(1.14, .102, .012) + x * (float3(.25, .188, .018) + x * float3(.061, .073, .046)));
    }
    float3 starBody(float3 c, float2 q, float size, float deform, float glow, float id) {
        float t = phase;
        float2 p = q / size;
        float a = atan2(p.y, p.x);
        float pull = deform * pow(sat(.5 + .5 * cos(a)), 10.);
        p.x /= 1. + pull;
        p.y *= 1. + .105 * deform;
        float r = length(p) + .00001;
        float2 h = p / r;
        float z = sqrt(max(0., 1. - r * r));
        float lon = atan2(p.x, max(.001, z)) + .45 * pow(sat(1. - abs(p.y)), 2.) + .13 * sin(phase);
        float lat = asin(clamp(p.y, -1., 1.));
        float2 u = float2(lon, lat);
        float2 off = float2(cos(t), sin(t));
        float2 cells = u * 5.5 + float2(id, -11.) + off * .28;
        float2 swirl = flow(cells * .53, id) + .12 * flow(cells * 1.4 + off * .45, id);
        float k = fb(cells + swirl * 2.77);
        float sub = fb(cells * 4.3 + swirl * 12. - off * .6);
        float m = fb(cells * 12. + swirl * 28. + float2(sub, k) * 3.7);
        float crack = gau((k + .37 * sub + .16 * m - .8) * 20.);
        float molten = pow(max(.02, .35 * k + .51 * sub + .515 * m + .20 * crack - .29), 2.24);
        float light = .31 + .43 * k + 2.87 * molten + 1.53 * pow(m, 4.);
        float3 rock = pyre(light * (.56 + .68 * z + .31 * pow(1. - z, 6.)));
        float2 e = turn(.065 * sin(phase)) * h;
        float w = fb(e * 4.3 + id + off * .42);
        float f = fb(12. * e + w * 5. + r * 2.3 + off * .82);
        float h2 = fb(47. * e + f * 3.9 + id);
        float height = .038 + .66 * pow(w, 3.) + .29 * pow(f, 5.) + .031 * h2;
        float d = r - 1. + .011 * (h2 - .5);
        float fire = gau(d / max(.01, height)) * (.46 * w + .52 * f + 1.64 * h2 * h2);
        float3 corona = pyre(.65 * fire + .55 * gau(d * 4.1) + .96 * gau(d * 47.));
        float3 flares = float3(0.);
        for (int i = 0; i < 7; i++) {
            float fi = float(i);
            float3 uhash = hashField(float2(fi + 12.4, id));
            float2 local = turn(fi * 2.641 + .51 * uhash.z) * (p);
            float ht = .11 + .18 * uhash.x + .041 * cos(t + fi);
            local.x -= .945;
            local.y += local.x * (.87 * uhash.y - .43);
            float delta = length(local * float2(1., 1.74)) - ht;
            float knots = fb(local * 48. + uhash.z * 13. + off * 1.);
            delta += (knots - .49) * .063;
            flares += pyre((.82 * gau(delta * 117.) + .35 * gau(delta * 42.)) * (.18 + 1.85 * knots) *
                           smoothstep(.01, .17, local.x));
        }
        c = c * sat(.55 + 1.3 * d) + corona * glow + flares + pyre(.19) * exp(-abs(d) * 1.8);
        c = mix(rock, c, smoothstep(-.005, .007, d));
        c += pyre(1.7 * gau(d * 149.) + .6 * gau(d * 58.)) * .64;
        c += float3(1., .14, .013) * (.37 * gau(.92 * r) + .21 * gau(d * 2.9));
        return c;
    }
    float3 transfer(float2 p) {
        float t = phase;
        float surge = form;
        float3 c = sky(p, farTint) * .53;
        float2 local = turn(-.217 - .025 * sin(t)) * p;
        float2 star = float2(-.819 - .026 * cos(t), .013 * sin(t));
        float2 anchor = float2(.759 + .024 * cos(t), -.011 * sin(t));
        float2 q = local - star;
        float2 j = local - anchor;
        float2 orb = float2(cos(t), sin(t));
        float3 blue = float3(.083, .45, 1.);
        c += aurora(p * .67, float3(.54, .08, .135), float3(.37, .27, 1.)) * .22;
        c += float3(.18, .24, .83) * .15 * gau(length(j) * 1.3);
        float extent = .514 + .042 * surge + .028 * sin(seed - 3.);
        c = starBody(c, q, extent, .26 + .178 * surge, .85, 19.84 + (seed - 3.));
        float2 disk = j / (1. + .29 * amount) * float2(1., mix(2.04, 1.40, surge));
        float r = length(disk) + .0001;
        float2 h = disk / r;
        float a = atan2(h.y, h.x);
        float x1 = sqrt(r);
        float2 spin = turn(11. * x1 + t) * h;
        float gas = fb(3.7 * spin + 31. * r + 22. + (seed - 3.));
        float fil = fb(float2(r * 85. + 3. * gas, 33.) + spin * 2.85);
        float bright = .55 + .45 * cos(a * 2. + x1 * 26. + 2. * t + .44 * gas);
        float ring = .83 * gau((r - .30) * 4.9) + .24 * gau((r - .478) * 11.);
        float3 fuel = mix(float3(.085, .27, 1.), float3(1., .19, .046), smoothstep(.21, .5, r));
        float hot = pow(sat(.84 * fil + .56 * gas + .22 * bright - .384), 2.15) * ring * 4.8;
        c += fuel * (hot + .112 * ring) + float3(.37, .54, 1.) * hot * hot * 1.2;
        c += blue * .14 * gau(length(j * float2(1., 1.5)) * 2.28);
        float distance = anchor.x - star.x;
        float u = (local.x - star.x - .44) / max(.1, distance - .44);
        float v = clamp(u, 0., 1.);
        float top = (.225 + .103 * surge + .019 * cos(t)) * (1. + .29 * amount);
        float height = top * smoothstep(.009, 1., v) - .053 * sin(TAU * v) * sat(2. * v);
        height += .021 * sin(phase + v * 6.) * sin(3.14159265 * v);
        float thickness = (1. + .44 * amount) * (.046 + .14 * sq(v - .47) + .053 * surge) *
                          (.68 + .98 * smoothstep(.63, 1., v));
        float inv = local.y - height;
        float z = inv / thickness;
        float g = 0.;
        float2 drift = orb * .44;
        // Fine filaments contribute only within the transfer stream.
        if (u > .06 && u < 1.19 && abs(z) < 4.) {
            for (int i = 0; i < 6; i++) {
                float fi = float(i);
                float center = (fi - 2.5) * .43 * cos(v * (5. + 2.3 * surge) - t + .47 * fi);
                float stripe = fb(float2(u * 7.4, z * 4. + 14.8 * fi) + drift);
                float delta = z - center - (stripe - .5) * .71;
                float mist = fb(float2(u * 14., z * 11.) + stripe * 2.36 + fi * .91);
                float pulse = .73 + .27 * cos(u * 34. - t * 4. + fi);
                g += (1.9 * gau(delta * 10.) + .23 * gau(delta * 2.32)) * pulse * mist;
            }
        }
        float strength = smoothstep(.06 + .095 * surge, .28 + .10 * surge, u) * (1. - smoothstep(.78, 1.19, u));
        float light = (g + .33 * gau(z * .74) + .083 * gau(z * .28)) * strength * (.91 + .28 * surge);
        c += mix(pyre(1.83 * light), float3(.17, .42, 1.) * light * 2.2 + sq(light) * float3(.2, .45, 1.),
                 smoothstep(.49, .92, v));
        c += float3(1., .24, .035) * .25 * gau(z * .17) * strength;
        float rr = length(j);
        float b = .123;
        float nz = sqrt(sat(1. - sq(rr / b)));
        float skin = fb(j * 59. + orb + 13.);
        float3 starColor = float3(.29, .73, 1.) * (1.8 + skin * 2.) * (.64 + .88 * nz);
        c = mix(starColor, c, smoothstep(b - .003, b + .001, rr));
        c += float3(.54, .82, 1.) * (2.45 * gau((rr - b) * 89.) + .67 * gau(rr * 5.));
        float2 jet = turn(.092 * sin(t)) * j;
        float J = abs(jet.y);
        c += blue * exp(-3.76 * J) *
             (1.65 * gau(jet.x / (.006 + J * .054)) + .35 * gau(jet.x / (.06 + J * .15))) *
             (.87 + .13 * cos(20. * J - t * 3.));
        c += float3(.28, .43, 1.) * (.75 * gau(rr * 3.83) + .28 * gau(rr * 2.31));
        return c;
    }

    // Spectral filaments along the remnant shell.
    float3 remnant(float2 p) {
        float style = form;
        float t = phase;
        float2 offset = float2(.097, -.029);
        float2 uv = turn(-.319) * (p - offset);
        float2 q = uv * float2(.79, 1.32);
        float2 wind = float2(cos(t), sin(t));
        float3 c = sky(p, farTint) * .59;
        float3 teal = float3(.016, .82, 1.);
        float3 red = float3(1., .108, .022);
        float3 gold = float3(1., .457, .109);
        float3 blue = float3(.081, .235, .91);
        float s = 14.81 + style * 35.31 + (seed - 3.);
        float2 f = flow(q * 2.1 + s + .025 * wind, s);
        float2 a = flow(q * 6.9 + f * 1.6 + 4. + wind * .047, s);
        float2 b = flow(q * 19.2 + 4.8 * f + 2.21 * a + wind * .059, s);
        float2 e = flow(q * 51. + 8.2 * f + 3.13 * a + 1.9 * b + wind * .093, s);
        float2 field = q + .36 * f + .092 * a + .038 * b + .011 * e;
        float r = length(field) + .0001;
        float2 h = field / r;
        float theta = atan2(h.y, h.x);
        float fil = fb(65. * field + float2(s, 27.));
        float m = fb(4. * field + f * 1.4 + 23.);
        float detail = fb(24. * field + 1.6 * a + float2(s, s + .2));
        float cold = smoothstep(-.73, .85, h.y * .53 - h.x * .79 + 1.6 * f.y - .33 * sin(4. * theta));
        float pulse = .91 + .09 * cos(3. * theta - t);
        float sym = cos(2. * theta - .82);
        float center = .845 + .19 * amount + .071 * sin(3. * theta + 2.12) + .068 * cos(7. * theta + 3. * m) -
                       .158 * style * sym + .064 * style * sin(5. * theta - .8);
        float ridge = r - center;
        float ripples = fb(h * 6.3 + field * 1.89 + s);
        float bright = pow(sat(.81 * m + .61 * ripples + .39 * fil - .33), 2.2) * 1.82;
        float gas = pow(max(.01, .48 * fil + .61 * detail + .68 * m + .78 * ripples - .98), 2.);
        c += mix(blue, red * .48, cold) * gas * (.20 * gau(2.41 * ridge) + .046 * gau(1.25 * r));
        float3 outer = float3(0.);
        // The most displaced filament is still inside this shell band.
        if (ridge > -.72 && ridge < .55) {
            for (int i = 0; i < 13; i++) {
                float v = float(i) / 12.;
                float3 z = hashField(float2(s - 18., float(i) + 4.5));
                float rr = ridge - .037 + .261 * v;
                float2 base = field * (1.79 + 1.45 * v) + 22. * z.xy;
                float froth = fb(base * 6. + 1.3 * b + .092 * wind);
                float x = rr + .047 * sin(theta * 5. + v * 5.8 - 1.) + .038 * (detail - .53) +
                          .185 * (froth - .52) + .13 * (a.x + f.y) * cos(v * 4.2);
                float thickness = .00088 + .00244 * z.z;
                float texture1 = fb(21. * field + float2(32. * x, 6.) + z.xy * 11.);
                float hot =
                    (.16 + .84 * pow(sat(1.61 * froth - .21 + z.y * .15), 2.)) * (.27 + texture1 * texture1 * 3.);
                float power = 1.61 * gau(x / thickness) + .39 * gau(x * 79.) + .051 * gau(x * 24.);
                float3 hue = mix(teal, red, smoothstep(.09, .91, cold + .19 * (v - .5) + .26 * (z.x - .5)));
                hue = mix(hue, blue, (1. - cold) * .46 * (1. - v));
                outer += hue * power * hot * (1. - .85 * style * smoothstep(.52, .92, cos(4. * theta + 3. * m)));
                outer += mix(red, gold, cold) * (.73 * gau((x - .023) * 227.) + .03 * gau((x - .028) * 27.)) * hot *
                         (.38 + .43 * v);
            }
        }
        c += outer * (.43 + 2.1 * bright) * pulse * (.18 + .69 * detail + .62 * fil);
        float low = fb(q * 3.25 + s + f * 2.47);
        float high = fb(8. * q + 1.79 * a + 17.);
        float density = max(0., low + high * .63 + detail * .39 + fil * .3 - .73);
        float3 base = mix(float3(.039, .134, .436), float3(.55, .05, .083), smoothstep(.14, .8, low + f.y));
        c += base * pow(density, 3.) * gau(r * .96) * .93;
        float A = atan2(q.y, q.x);
        float2 unit = normalize(q + .00001);
        float ray = fb(35. * unit + 2.9 * field + s);
        float central = pow(max(.01, ray * .67 + m * .61 + detail * .78 - .85), 1.74);
        c += mix(blue, teal, fil) * central * .41 * gau(length(q) * 2.47) * (.65 + .35 * cos(6. * A - 3.));
        c += float3(.92, .32, .13) * density * .09 * gau((r - .37) * 4.);
        float trough = fb(q * 5. + f * 1.91 - s);
        float extinction = smoothstep(.48, .81, .53 * high + .45 * trough + .18 * fil);
        c *= 1. - extinction * .67;
        float previous = seed;
        seed = skySeed;
        c += stars(p + float2(33., 12.), 58., .12) * .37;
        c += stars(p + float2(.3, 50.), 127., .155) * .35;
        seed = previous;
        float2 p0 = p - offset;
        c += spark(p0, float3(.53, .81, 1.), .0051) * 1.72;
        c += float3(.32, .68, 1.) * gau(length(p0) * 7.6) * .133;
        c += blue * .34 * gau(p0.x * 128.) * gau(p0.y * 7.);
        return c;
    }

    // A lunar silhouette passes a limb-darkened sun. A thin exposed photosphere,
    // notches along the lunar limb and a moving highlight form the diamond ring.
    float3 eclipse(float2 p) {
        float2 q = p - float2(.034, -.027);
        float r = length(q) + .000001;
        float2 h = q / r;
        float a = atan2(h.y, h.x);
        float t = phase;
        float2 drift = float2(cos(t), sin(t));
        float3 c = sky(p, farTint) * .51;
        float radius = .528;
        float3 hot = float3(1., .56, .24);
        float3 pearl = float3(.59, .76, 1.);
        float3 scarlet = float3(1., .086, .006);
        float d = r - radius;
        float angle = 2.48 + .18 * sin(t) + .3 * sin((seed - 3.) * 1.19);
        float2 direction = float2(cos(angle), sin(angle));
        float distance = .021 + .008 * cos(t) + .013 * amount;
        float2 v = q + direction * distance;
        float mr = length(v);
        float lunar = mix(.551, .478, form) - amount * .023;
        float2 limb = v / max(.0001, mr);
        float terrain = fb(limb * 77. + seed) + .39 * fb(limb * 230. + 11. + seed);
        float dm = mr - lunar - .0038 * (terrain - .67);
        float aa = max(.0003, fwidth(dm));
        float exposed = smoothstep(-aa, aa, dm);
        float along = 1. - smoothstep(-aa, aa, d);
        float2 u = turn(.11 * sin(2. * a + .51) * d + .025 * drift.y) * h;
        float band = fb(4.3 * u + seed + drift * .18);
        float streak = fb(68. * u + 2.7 * band + drift * .21);
        float high = fb(232. * u + 2.5 * streak + 9. * band + .44 * drift);
        float beads = fb(35. * u + seed + .44 * drift);
        float jet = pow(sat(.56 + .41 * cos(2. * a - .56) + .31 * (band - .5)), 2.);
        float spread = .078 + .28 * jet + .17 * sq(band);
        float rays = pow(sat(.48 * band + .65 * streak + .64 * high - .36), 3.);
        float corona = (rays * 2.87 + .12) * gau(max(.0, d) / spread);
        float arc = max(.02, .94 * beads + .5 * high - .32);
        float prominences = (1.14 * gau(d * 95.) + .66 * gau(d / (.017 + .12 * sq(beads)))) * arc;
        c += hot * (.045 + .04 * jet) * gau(d * 1.98);
        c += pearl * (corona + .49 * gau(d * 12.) + 1.64 * gau(d * 81.));
        c += scarlet * (prominences * 1.76 + 3.6 * gau(d * 238.));
        float surface = .88 + .12 * fb(73. * q + drift + seed);
        c += along * surface * float3(12., 6., 2.35);
        float3 night = float3(.0011, .0015, .004);
        night += float3(.003, .006, .012) * pow(sat(mr / lunar), 4.) * (.33 + fb(14. * v + seed));
        c = mix(night, c, exposed);
        float2 delta = q - radius * direction;
        float shine = (.23 + .77 * smoothstep(-.006, .008, distance + radius - lunar)) * (1. - .77 * form);
        float2 tangent = turn(-angle) * delta;
        c += hot * (2.2 * gau(dm * 178.) + .39 * gau(dm * 49.)) * gau(d * 42.) * (.31 + 1.61 * beads);
        c += shine * (spark(delta, float3(1., .82, .54), .014) * 4.3 +
                      hot * (.95 * gau(length(delta) * 9.) + .24 * gau(length(delta) * 3.1)));
        c += .58 * shine * float3(1., .68, .32) * gau(tangent.x * 86.) * gau(tangent.y * 4.1);
        c += .31 * shine * pearl * gau(delta.y * 263.) * gau(delta.x * 1.83);
        return c;
    }
"""#
