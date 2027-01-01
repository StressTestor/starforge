// The two planetary scenes share the same sky and phase as the other subjects.
let planetShader = #"""
    // Ring-plane intersection and two-way shadows.
    float densityOfIce(float d, float style) {
        float idx = (d - .8) * (1. + .09 * style);
        float grain = n(float2(740. * idx, 14.6 + seed - 3.));
        float bands = fb(float2(idx * 54., 44.7));
        float minor = .5 + .5 * sin(d * 386. + bands * 5.) * (1. - smoothstep(.0015, .0078, fwidth(d)));
        float b = band(d, 1.19, 1.64, .009) * (.16 + .33 * bands) +
                  band(d, 1.646, 2.061, .004) * (.75 - .28 * bands) +
                  band(d, 2.108, 2.479, .008) * (.32 + .41 * bands);
        b += band(d, 2.51, 2.564, .009) * .12 + band(d, 2.60, 2.609, .006) * .49;
        b *= 1. - (.82 * band(d, 2.284, 2.306, .004) + .82 * band(d, 1.45, 1.507, .009) +
                   .69 * band(d, 1.74, 1.748, .003));
        b *= 1. - (1. - smoothstep(.0, .2, abs(d - 1.58))) * .5;
        b += .34 * gau((d - 1.977) * 51.) + .67 * gau((d - 2.104) * 199.);
        return b * (.45 + .64 * grain + .28 * minor + .51 * (bands - .5));
    }
    float3 ringworld(float2 p) {
        float style = form;
        float3 c = sky(p, farTint) * .90;
        float2 origin = float2(.198, -.021);
        float rad = .596;
        float tilt = .315 + .08 * sin((seed - 3.) * .51);
        float2 q = turn(-tilt) * (p - origin) / rad;
        float r = length(q);
        float si = mix(.264, .537, style) + .147 * amount;
        float co = sqrt(1. - si * si);
        float3 axis = float3(0., co, si);
        float3 light = normalize(float3(-.82, .71, -.63));
        float3 warm = float3(1., .531, .205);
        float3 cool = float3(.18, .58, .92);
        float3 nrm = float3(q, sqrt(max(0., 1. - r * r)));
        float diffuse = dot(nrm, light);
        float day = sat(diffuse);
        float limb = 1. - nrm.z;
        float lat = dot(nrm, axis);
        float lon = atan2(nrm.x, nrm.z * co - nrm.y * si);
        float2 twist = turn(.42 * lat + phase) * float2(cos(lon), sin(lon));
        float2 u = float2(1.41 * q.x, lat * 25.) + twist * .81;
        float eddy = fb(u + seed * 2.3);
        float2 poles = flow(u * 1.5 + twist * .87, seed);
        float bands = fb(float2(lat * 47., 2.1) + poles * .83 + eddy * .82);
        float fine = fb(float2(lat * 268., 5.) + poles * 3.4 + twist * .49 + q * 2.6);
        float zones = fb(float2(lat * 9., 142. + (seed - 3.)));
        float s = sat(zones * .72 + bands * .67 + fine * .46 - .51);
        float3 paint = mix(float3(.064, .155, .24), float3(.46, .79, .975), s);
        paint = mix(paint, float3(.72, .51, .35), .75 * smoothstep(.63, .86, zones + fine * .169));
        paint *= .69 + .44 * fine + .36 * eddy;
        float sunLine = dot(axis, light);
        float t = -lat / sunLine;
        float3 cross = nrm + light * t;
        float shadowRadius = length(cross);
        float sh = 1. - sat(densityOfIce(shadowRadius, style) * 1.32) * step(0., t);
        float3 body = paint * (1.51 * pow(day, .82) * sh * float3(1.8, 1.01, .67) + float3(.015, .029, .057));
        float ray = dot(q, light.xy);
        float3 atm = mix(cool, warm * 2., smoothstep(.2, .92, ray));
        body += pow(limb, 3.) * atm * (.024 + .19 * day + .72 * sunLine * day);
        body += .09 * pow(limb, 2.) * float3(.08, .19, .45);
        c = mix(body, c, smoothstep(.998, 1.002, r));
        float halo = max(.002, ray + .11);
        c += atm * (.08 + halo * halo * 1.32) *
             (.84 * gau((r - 1.) * 144.) + .44 * gau((r - 1.) * 43.) + .065 * gau((r - 1.) * 6.));
        c += .026 * warm * gau((r - 1.) * 2.3) * halo;
        float3 local = float3(q, -q.y * co / si);
        float rho = length(local);
        float a = atan2(q.y / si, q.x);
        float dist = length(local + light * max(0., -dot(local, light)));
        float shadow = smoothstep(.954, 1.034, dist);
        float density = densityOfIce(rho, style);
        float far = 1. - smoothstep(-.002, .002, q.y);
        float visible = max(far, smoothstep(.999, 1.003, r));
        float scatter = pow(sat(.56 + .44 * cos(a + 2.68)), 4.);
        float3 ice =
            mix(float3(.42, .30, .18), float3(1., .795, .492), smoothstep(.19, .81, fb(float2(rho * 36., 3.))));
        float little = fb(float2(rho * 78., 8.) + turn(phase) * float2(cos(a), sin(a)) * .66);
        ice = ice * (.57 + .84 * little) * (.035 + shadow * (.93 + 1.35 * scatter + .54 * max(0., -sin(a))));
        ice += float3(.038, .082, .12) * (.51 + .49 * shadow);
        float op = sat(density * 1.28) * visible;
        c = mix(c, ice * (1.2 + 1.4 * density), op);
        c += warm * .064 * scatter * band(rho, 1.12, 2.75, .28) * visible;
        float2 sun = p - float2(-1.43, .57);
        c += spark(sun, float3(1., .68, .32), .008) * 1.1 +
             warm * (.85 * gau(length(sun) * 8.) + .085 * gau(length(sun) * 2.53));
        c += float3(1., .69, .47) * .22 * gau(sun.y * 490.) * gau(sun.x * 2.47);
        c = smallWorld(c,
                       p - float2(-.945 + .10 * sin(seed - 3.), .402 + .18 * sin((seed - 3.) * .51)) -
                           .034 * float2(cos(phase), sin(phase)),
                       .081, light, float3(.65, .57, .48), 18.);
        c = smallWorld(c,
                       p - float2(1.05 + .18 * sin((seed - 3.) * .73), -.48 + .20 * sin((seed - 3.) * 1.71)) -
                           .038 * float2(sin(phase), cos(phase)),
                       .127, light, float3(.48, .63, .86), 227.);
        return c;
    }

    // Ion and dust tails over the night side of a planet.
    float3 comet(float2 p) {
        float t = phase;
        float style = form;
        float2 wind = float2(cos(t), sin(t));
        float3 cold = float3(.071, .33, 1.);
        float3 c = sky(p, farTint) * .73;
        float3 gold = float3(1., .389, .092);
        float3 coral = float3(.92, .133, .072);
        float2 head = float2(-.698, .026) + float2(.064 * cos(t), .026 * sin(t));
        float2 trail = turn(-.255 + .06 * sin(seed - 3.)) * (p - head);
        float u = max(.0, trail.x);
        float v = trail.y;
        float r = length(p - head);
        float positive = smoothstep(-.036, .05, trail.x);
        float spread = (.011 + .061 * u + .026 * style * u) * (1. + .63 * amount);
        float v1 = (v + .008 * u * sin(5. * u - t * 2.)) / spread;
        float v2 = (v - .108 * amount * u * (1. - 2. * style) - (.086 - .14 * style) * u * u -
                    (.054 - .16 * style) * u) /
                   (.016 + .108 * u + .021 * u * u);
        float2 downstream = float2(cos(4.2 * u - t * 2.), sin(4.2 * u - t * 2.));
        float clouds = fb(float2(u * 3., v2 * 2.3) + downstream * .39 + 31. + (seed - 3.));
        float g = fb(float2(u * 7.1, v2 * 7.3 + clouds * 2.) + downstream * .7 + 11.);
        float mist = pow(max(.02, clouds * .66 + g * .45), 2.42);
        float tail = positive * gau(v2 * .946) * exp(-.835 * u);
        float3 dust = mix(float3(.83, .57, .29), float3(1., .88, .58), sat(1.1 * g));
        c += dust * tail * (.176 + 2.8 * mist);
        c += dust * gau(v2 * .72) * exp(-.71 * u) * positive * .23;
        float2 xx = float2(1.8 * u, 1.1 * v1);
        float low = fb(xx + downstream * .39 + 50.);
        float fine = fb(float2(4.2 * u, v1 * 9.) + 3. * low + wind * .29 + 13.);
        float ribbon = 0.;
        // Skip fine ion strands outside the widest possible tail.
        if (positive > 0. && abs(v1) < 4.5) {
            for (int i = 0; i < 13; i++) {
                float fi = float(i);
                float3 val = hashField(float2(fi + 5., 21.423 + (seed - 3.)));
                float bend =
                    .19 * sin((3.41 + 2.22 * val.x) * u - t * 2. + fi * .45) + .23 * cos(8. * u + fi * 4. - t * 3.);
                float d = v1 - ((val.z - .5) * 2.7 + bend + 1.17 * (low - .5) + .32 * (fine - .5));
                float residue = fb(float2(u * 4., fi * 8.4 + 3. * d) + downstream * .32 + val.z);
                ribbon += (gau(d * (13. + 17. * val.y)) + .11 * gau(d * 3.2)) * residue * residue;
            }
        }
        float ion = positive * exp(-.691 * u) * (3.64 * ribbon + .39 * gau(v1) * (1. + low));
        float3 ice = mix(float3(.083, .42, 1.), float3(.29, .89, 1.), sat(1. - .86 * u));
        c += ice * ion + float3(.71, .99, 1.) * ion * ion * .32;
        c += cold * positive * gau(v1 * .48) * exp(-.81 * u) * .29;
        float3 coma = float3(.163, 1., .788);
        c += coma * (.35 * gau(r * 6.5) + 1.2 * gau(r * 16.) + 2.4 * gau(r * 32.));
        c += spark(trail, float3(.61, 1., 1.), .0094) * 1.89;
        c += float3(.65, .89, 1.) * .38 * gau(v * 41.) * gau(r * 7.8);
        for (int j = 0; j < 8; j++) {
            float fj = float(j);
            float3 h = hashField(float2(fj, 17.31 + (seed - 3.)));
            float tx = .064 + 1.21 * h.z;
            float offx = (.031 + tx * .28) * sin(fj * 9.2) + .015 * sin(t + fj);
            float2 d = trail - float2(tx + .18 * style + .03 * cos(t + fj), offx * (.46 + .68 * style));
            float w = d.y - d.x * (.37 * h.y - .27);
            float s = .0019 + .004 * h.x;
            float tail1 =
                gau(w / (s * 1.2 + max(.0, d.x) * .033)) * smoothstep(-s, s, d.x) * exp(-max(.0, d.x) * 10.);
            c += mix(cold, gold, h.y) * (2.46 * gau(length(d) / s) + .59 * tail1) * (.12 + style * 2.12);
        }
        float rr = 4.47;
        float2 q = p - float2(-.328, -rr - .41);
        float d = length(q) - rr;
        float arc = atan2(q.x, q.y);
        float sunx = -1.409;
        float arcSun = asin((sunx + .328) / rr);
        float2 sun = p - float2(sunx, rr * (cos(arcSun) - 1.) - .407);
        float delta = abs(arc - arcSun);
        float twilight = exp(-delta * 6.61);
        float3 glow = mix(cold, float3(1., .23, .071), saturate(1.49 * twilight));
        float3 atmosphere = glow * (.257 * gau(d * 11.) + .72 * gau(d * 48.)) +
                            mix(float3(.32, .7, 1.), float3(1., .68, .28), twilight) * 2.3 * gau(d * 159.);
        float z = sqrt(sat(1. - dot(q, q) / (rr * rr)));
        float2 land = float2(arc * rr, z * rr);
        float terrain = fb(land * 3.91 + 34. + (seed - 3.));
        float hills = fb(land * 21.23 + 1.91 * terrain + 14.);
        float air = fb(land * 12.2 + flow(land * 3.11, 22.) * 2.9 + wind * .13);
        float dots = fb(land * 134. + 19.);
        float city = smoothstep(.56, .73, hills * .51 + terrain * .5);
        float lights = city * smoothstep(.515, .871, dots) * .91;
        float3 surface = float3(.004, .013, .046) * (.29 + .47 * terrain + .72 * hills);
        surface += float3(.056, .165, .54) * exp(-z * 8.1) * (.18 + pow(air, 2.) * 1.52);
        surface += float3(1., .39, .088) * lights * sat(1.6 * z + .1);
        float3 refl = float3(1., .35, .106) * pow(twilight, 5.) * exp(-z * 6.13) * (hills * .69 + .25 + air);
        surface += refl;
        c = mix(surface, c, smoothstep(-.004, .002, d));
        c += atmosphere * (.56 + 1.8 * twilight);
        c += float3(1., .414, .163) *
             (1.4 * gau(length(sun) * 11.) + .5 * gau(length(sun) * 4.) + .14 * gau(length(sun) * 1.75));
        c += float3(1., .38, .083) * .62 * gau(sun.y * 241.) * gau(sun.x * 1.04);
        c += spark(sun, float3(1., .62, .28), .012) * .87;
        return c;
    }
"""#
