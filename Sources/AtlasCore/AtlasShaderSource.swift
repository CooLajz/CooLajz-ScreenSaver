/// Geometry and light calculations shared by the GPU backends. The web build
/// translates the typed shader subset to GLSL ES, keeping the scene definitions here.
enum AtlasShaderSource {
    static let source = """
    struct Uniforms {
        float4 viewport, style, phase, sourceShape, targetShape, sourceFrame, targetFrame, morph, weave, harmonicsA, harmonicsB, weights, detail, orbit, layoutFrame, tint;
        float4 clock;
        uint4 clockDigits;
        float4 christmas, treeFrame;
    };
    struct Segment { float4 endpoints; float4 appearance; };
    constant float2 snowflakeArm[] = {\(AtlasField.snowflakeArm.map { "float2(\($0.x),\($0.y))" }.joined(separator: ","))};
    float2 rotate(float2 p,float angle) {
        return float2(p.x*cos(angle)-p.y*sin(angle),p.x*sin(angle)+p.y*cos(angle));
    }
    bool isOpen(float4 shape) { return shape.x == 9.0 || shape.x == 13.0; }
    float2 outline(float angle,float4 shape,float tiltPhase) {
        int kind = int(shape.x);
        float2 unit = float2(cos(angle),sin(angle));
        if (kind == 5) {
            float2 p = float2(unit.x,shape.z*sin(2.0*angle)*(1.0+shape.y*unit.x));
            return float2(p.x*cos(shape.w)-p.y*sin(shape.w),p.x*sin(shape.w)+p.y*cos(shape.w));
        }
        if (kind == 10) {
            const uint count = \(AtlasField.snowflakeArm.count-1)u;
            float ring = fract(angle/6.28318530718)*6.0;
            uint sector = min(5u,uint(ring));
            float along = (ring-float(sector))*float(count);
            uint edge = min(count-1u,uint(along));
            float2 p = mix(snowflakeArm[edge],snowflakeArm[edge+1u],along-float(edge));
            p.y *= 1.0-(1.0-shape.z)*clamp((p.x-0.10)*4.0,0.0,1.0);
            return rotate(p,float(sector)*1.0471975512+shape.w);
        }
        if (kind == 11) {
            float a = angle*shape.y, b = 2.0*angle;
            float r = 0.68+shape.z*cos(a), tilt = 0.54+0.48*sin(tiltPhase+shape.w);
            return float2(r*cos(b),r*sin(b)*cos(tilt)+shape.z*sin(a)*sin(tilt));
        }
        if (kind == 12) {
            float y = (13.0*unit.x-5.0*cos(2.0*angle)-2.0*cos(3.0*angle)-cos(4.0*angle)+2.0)/16.0;
            return float2(-unit.y*unit.y*unit.y*shape.z,y);
        }
        float radius = 1.0;
        if (kind == 6) {
            radius = 1.0-shape.z+shape.z*cos(shape.y*(angle-shape.w));
        } else if (kind == 7) {
            radius = pow(pow(abs(unit.x),shape.z)+pow(abs(unit.y),shape.z),-1.0/shape.z);
        } else if (kind == 8) {
            radius = pow(pow(abs(unit.x),2.0/3.0)+pow(abs(unit.y),2.0/3.0),-1.5);
        } else if (kind == 1 || kind == 2 || kind == 3) {
            bool star = kind == 1;
            int count = int(shape.y)*(star ? 2 : 1);
            float step = 6.28318530718/float(count);
            float position = (angle-shape.w)/step;
            int edge = int(floor(position));
            float delta = fract(position)*step;
            float a = star && ((edge&1) != 0) ? shape.z : 1.0;
            float b = star && ((edge&1) == 0) ? shape.z : 1.0;
            radius = a*b*sin(step)/max(0.0001,b*sin(step-delta)+a*sin(delta));
        }
        return unit*radius;
    }
    float2 harmonicField(float phi,float q,float4 frequencies,constant Uniforms &u) {
        float3 phases = float3(u.phase.x,u.phase.z,u.detail.x);
        float2 p = float2(0);
        for (uint j=0u; j<3u; ++j) {
            float k = frequencies[j];
            float twist = q*u.phase.y*(1.0+0.4*float(j))+sin(q*3.14159265359)*0.25*sin(u.detail.x+float(j)*1.0471975512);
            float phaseOrder = frequencies.w*(k>1.0 ? 1.0 : -1.0);
            float a = k*phi+phaseOrder*(phases[j]+twist);
            p += float2(cos(a),sin(a))*u.weights[j];
        }
        return p;
    }
    float2 mappedFilament(float2 z,float2 base,float full,float q,float scale,float excursion,
                          uint layer,float4 shape,float4 frame,float phase) {
        if (isOpen(shape)) {
            float s = full/3.14159265359-1.0;
            float2 drift = (z-base)*0.12;
            float spread = layer == 0u ? 0.0 : (q-0.5)*(0.15+0.19*excursion);
            float2 raw;
            if (shape.x == 9.0) {
                raw = float2(s,shape.z*sin(3.14159265359*s)+0.10*sin(6.28318530718*s-phase)+spread);
            } else {
                float r = mix(shape.z,1.0,(s+1.0)*0.5);
                float angle = full*shape.y+shape.w+0.32*sin(phase);
                raw = float2(r*cos(angle),r*sin(angle)+spread);
            }
            return (raw+drift)*frame.xy+frame.zw;
        }
        float r = length(z);
        float exterior = 1.07+0.20*q+0.90*r;
        float radius = mix(r*scale,exterior,excursion);
        float excess = max(0.0,radius-1.0);
        radius = radius<=1.0 ? radius : 1.0+excess*rsqrt(1.0+excess*excess/0.16);
        float2 raw = outline(atan2(z.y,z.x),shape,phase)*radius;
        return raw*frame.xy+frame.zw;
    }
    float2 figure(float full,uint layer,constant Uniforms &u) {
        float openness = (isOpen(u.sourceShape) ? 1.0-u.morph.x : 0.0)+(isOpen(u.targetShape) ? u.morph.x : 0.0);
        float phi = mix(full,3.14159265359,0.18*openness);
        float q = layer == 0u ? 0.0 : float(layer-1u)/(u.weave.x-2.0);
        float influence = layer == 0u ? 0.0 : u.weave.y+u.weave.z*pow(q,u.detail.w);
        float scale = layer == 0u ? 1.0 : u.detail.y-(u.detail.y-u.detail.z)*pow(q,u.weave.w);
        float excursion = layer == 0u ? 0.0 : clamp(u.orbit.x+u.orbit.y*(2.0*q-1.0)+u.orbit.z*sin(q*3.14159265359),0.0,1.0);
        excursion = excursion*excursion*excursion*(excursion*(excursion*6.0-15.0)+10.0);
        float2 base = float2(cos(phi),sin(phi));
        float2 z = base;
        if (layer != 0u) {
            float2 secondary = mix(harmonicField(phi,q,u.harmonicsA,u),harmonicField(phi,q,u.harmonicsB,u),u.weights.w);
            z = z*(1.0-influence)+secondary*influence;
        }
        float2 a = mappedFilament(z,base,full,q,scale,excursion,layer,u.sourceShape,u.sourceFrame,u.phase.w);
        float2 b = mappedFilament(z,base,full,q,scale,excursion,layer,u.targetShape,u.targetFrame,u.phase.w);
        return rotate(mix(a,b,u.morph.x),u.layoutFrame.y)*u.layoutFrame.x;
    }
    // Seven fine strokes per digit. The mask leaves a fixed place for
    // every stroke, so digits changing at the minute never reorder segments.
    constant uint digitMasks[] = {63u,6u,91u,79u,102u,109u,125u,7u,127u,111u};
    constant float4 clockStrokes[] = {
        float4(-.235,.46,.235,.46), float4(.275,.41,.275,.05),
        float4(.275,-.05,.275,-.41), float4(.235,-.46,-.235,-.46),
        float4(-.275,-.41,-.275,-.05), float4(-.275,.05,-.275,.41),
        float4(-.235,0,.235,0)
    };
    struct ClockStroke { float2 a,b; float visible; };
    ClockStroke clockStroke(uint slot,constant Uniforms &u) {
        bool date = slot >= 30u;
        uint local = date ? slot-30u : slot;
        uint count = date ? 8u : 4u;
        float2 a,b;
        float visibility = 1.0;
        float row = date ? -.54 : (u.clock.y > .5 ? .30 : 0.0);
        float scale = date ? .47 : 1.0;
        if (local >= count*7u) {
            bool second = local != count*7u;
            float x = date ? (second ? .08 : -1.50) : 0.0;
            float y = date ? -.40 : (second ? -.17 : .17);
            a = float2(x-.026,y); b = float2(x+.026,y+.02);
        } else {
            uint digit = local/7u, edge = local%7u;
            uint shift = 4u*(count-1u-digit);
            uint old = ((date ? u.clockDigits.y : u.clockDigits.x)>>shift)&15u;
            uint next = ((date ? u.clockDigits.w : u.clockDigits.z)>>shift)&15u;
            float x = date ? (float(digit)-3.5)*.71+(digit>=2u ? .16 : 0.0)+(digit>=4u ? .16 : 0.0)-.16
                           : (float(digit)-1.5)*.73+(digit>=2u ? .13 : -.13);
            float4 ends = clockStrokes[edge]+float4(x,0,x,0);
            a = ends.xy; b = ends.zw;
            visibility = mix(float((digitMasks[old]>>edge)&1u),float((digitMasks[next]>>edge)&1u),u.clock.z);
        }
        return ClockStroke{a*scale+float2(0,row),b*scale+float2(0,row),visibility};
    }
    float2 clockPoint(ClockStroke stroke,float t,uint slot,uint layer,float q,constant Uniforms &u) {
        float2 p = mix(stroke.a,stroke.b,t);
        if (layer != 0u) {
            float2 direction = normalize(stroke.b-stroke.a);
            float2 normal = float2(-direction.y,direction.x);
            float phase = u.phase.x+u.morph.z*12.0+float(slot)*0.69+q*4.6;
            float bow = sin(t*3.14159265);
            p += normal*(.044*(q-.5)+.020*bow*sin(phase+t*6.2831853));
            p += direction*.012*sin(u.phase.z-u.morph.z*9.0+q*6.0+t*3.14159265);
        }
        // The composition travels and breathes, but both baselines stay level.
        float phase = u.clock.w;
        float scale = min(.92,.46*u.viewport.z)*(1.0+.10*sin(phase*2.0-.7));
        float2 travel = float2(.105*u.viewport.z*sin(phase),.12*sin(phase*2.0+.8));
        return (p*scale+travel)*float2(1,-1);
    }
    constant float2 treeOutline[] = {
        float2(0,-.98),float2(.24,-.53),float2(.13,-.53),
        float2(.42,-.08),float2(.27,-.08),float2(.59,.45),
        float2(.095,.45),float2(.095,.68),float2(-.095,.68),float2(-.095,.45),
        float2(-.59,.45),float2(-.27,-.08),float2(-.42,-.08),
        float2(-.13,-.53),float2(-.24,-.53),float2(0,-.98)
    };
    float treeWidth(float y) {
        if (y < -.53) return .24*clamp((y+.98)/.45,0.0,1.0);
        if (y < -.08) return mix(.13,.42,(y+.53)/.45);
        if (y <= .45) return mix(.27,.59,(y+.08)/.53);
        return y<=.68 ? .095 : 0.0;
    }
    float2 treeWorld(float2 p,constant Uniforms &u) {
        return p*u.treeFrame.z+u.treeFrame.xy;
    }
    float2 treePoint(float phi,uint layer,constant Uniforms &u) {
        float t = u.christmas.y;
        if (layer <= 3u) {
            float along = clamp(phi/6.28318530718,0.0,1.0)*15.0;
            uint edge = min(14u,uint(along));
            float f = along-float(edge);
            float2 start = treeOutline[edge], end = treeOutline[edge+1u];
            float2 p = mix(start,end,f);
            if (layer != 0u) {
                float2 normal = normalize(float2(-(end-start).y,(end-start).x));
                float ripple = .0035*float(layer)*sin(phi*7.0+t*(.42+.07*float(layer))+float(layer)*1.7);
                p += normal*ripple*sin(f*3.14159265);
            }
            // These are the actual morphing strands, not an overlay.
            return treeWorld(p,u);
        }
        float q = float(layer-1u)/12.0;
        if (layer >= 10u) {
            float y = .47+.19*(.5+.5*sin(phi));
            float x = .078*sin(float(2u+layer%3u)*phi+t*.30+q*4.0);
            return treeWorld(float2(x,y),u);
        }
        uint style = uint(u.treeFrame.w);
        float phase = t*(.16+.035*q)+q*4.8;
        float h,x;
        if (style == 0u) {
            // Satin lattice: several slow vertical windings interweave.
            h = .5+.5*sin(float(3u+layer%3u)*phi+.12*sin(t*.14+q*4.0));
            x = sin(float(7u+layer%5u)*phi+phase);
        } else if (style == 1u) {
            // Long garlands fold many times across the full canopy.
            h = .5+.5*sin(phi+.13*sin(t*.11+q*4.0));
            x = sin(float(13u+2u*(layer%3u))*phi+phase);
        } else if (style == 2u) {
            // Related harmonics form small rosettes rather than straight grids.
            h = .5+.5*(.75*sin(2.0*phi+.17*t+q*2.0)+.25*sin(5.0*phi-.09*t));
            x = .76*sin(9.0*phi+phase)+.24*sin(17.0*phi-.13*t+q*3.0);
        } else {
            // Moiré ribbons carry a continuous phase ripple along the weave.
            h = .5+.5*sin(4.0*phi+.16*sin(t*.12+q*5.0));
            x = sin(11.0*phi+.7*sin(3.0*phi-t*.11)+phase);
        }
        float y = -.94+1.37*h;
        x *= .94*treeWidth(y);
        return treeWorld(float2(x,y),u);
    }
    float festiveRandom(float n) {
        return fract(sin(n*127.1+311.7)*43758.5453);
    }
    float2 flamePoint(float angle,float size,float t,float phase) {
        float y = -.038-.025*cos(angle)*size;
        float x = .012*sin(angle)*size*(.72-.24*cos(angle));
        x += .004*sin(t*3.1+phase)*(.5+.5*cos(angle));
        return float2(x,y);
    }
    Segment christmasDecoration(uint index,constant Uniforms &u) {
        float2 a = float2(0), b = float2(0);
        float hue = .12, energy = .3, white = 0.0, accent = 1.0;
        float time = u.christmas.y, salt = u.christmas.z;
        if (index < \(AtlasChristmas.starSegments)u) {
            uint corner = index%10u, ring = index/10u;
            float phi = float(corner)*.62831853072-1.57079632679;
            float next = phi+.62831853072;
            float shimmer = .5+.5*sin(time*1.7+sin(time*.41)*1.8+float(corner)*.71);
            float glint = pow(.5+.5*sin(time*3.9+float(corner)*2.4+sin(time*.67)),9.0);
            if (ring < 4u) {
                float shrink = 1.0-float(ring)*.045;
                float r = ((corner&1u) == 0u ? .09 : .037)*shrink;
                float rn = ((corner&1u) == 0u ? .037 : .09)*shrink;
                float sway = .006*sin(time*.8);
                a = treeWorld(rotate(float2(cos(phi),sin(phi))*r,sway)+float2(0,-1.065),u);
                b = treeWorld(rotate(float2(cos(next),sin(next))*rn,sway)+float2(0,-1.065),u);
                energy = (.045+.045*shimmer+.13*glint)*(1.0-float(ring)*.12);
            } else {
                // Small moving highlights radiate from individual star tips.
                float r = (corner&1u) == 0u ? .087 : .041;
                a = treeWorld(float2(cos(phi),sin(phi))*r+float2(0,-1.065),u);
                b = treeWorld(float2(cos(phi),sin(phi))*(r+.011+.008*glint)+float2(0,-1.065),u);
                energy = .015+.12*glint;
            }
            energy *= u.christmas.w;
            // Negative appearance.w marks a local soft halo; its excess
            // below -1 retains the star's white highlight contribution.
            white = -1.0-(.12+.38*glint); accent = shimmer;
        } else if (index < \(AtlasChristmas.starSegments+AtlasChristmas.candleCount*32)u) {
            uint item = index-\(AtlasChristmas.starSegments)u, candle = item/32u, edge = item%32u;
            // Balanced anchors follow the three branch tiers. Small offsets
            // vary each visit without scrambling the whole composition.
            const float2 anchors[] = {
                float2(-.055,-.66),float2(.075,-.53),
                float2(-.13,-.37),float2(.17,-.24),
                float2(-.265,-.125),float2(.25,-.035),
                float2(-.18,.10),float2(.06,.065),
                float2(-.34,.245),float2(.32,.21),
                float2(-.07,.29),float2(.13,.385),
                float2(-.47,.405),float2(.465,.42)
            };
            float n = float(candle)+salt;
            float2 offset = float2(festiveRandom(n+27.0)-.5,festiveRandom(n+13.0)-.5)*.012;
            float2 centre = anchors[candle]+offset;
            hue = fract(float(candle)*.381966+salt*.01);
            float phase = float(candle)*2.39996;
            float flicker = .86+.09*sin(time*4.9+phase)+.05*sin(time*9.3+phase*2.0);
            if (edge < 4u) {
                const float2 body[] = {float2(-.009,0),float2(.009,0),float2(.009,-.026),float2(-.009,-.026),float2(-.009,0)};
                a = body[edge]; b = body[edge+1u];
                // The wax stays below the bloom extraction threshold;
                // emission and its white core belong to the flame alone.
                energy = .012; accent = 0.0;
            } else {
                uint local = edge-4u, ring = local/14u, e = local%14u;
                float size = (ring == 0u ? 1.0 : .52)*flicker;
                a = flamePoint(float(e)/14.0*6.28318530718,size,time,phase);
                b = flamePoint(float(e+1u)/14.0*6.28318530718,size,time,phase);
                energy = (ring == 0u ? .48 : .70)*flicker;
                white = ring == 0u ? .05 : .60;
            }
            uint order = (candle*5u+uint(salt*17.0)%14u)%14u;
            float delay = float(order)*.24+.08*festiveRandom(n+43.0);
            float ignition = clamp((time-5.0-delay)/.8,0.0,1.0);
            ignition = ignition*ignition*ignition*(ignition*(ignition*6.0-15.0)+10.0);
            energy *= u.christmas.w*ignition;
            a = treeWorld(a+centre,u); b = treeWorld(b+centre,u);
        } else if (index < \(AtlasChristmas.starSegments+AtlasChristmas.candleCount*32+AtlasChristmas.snowCount*18)u) {
            uint local = index-\(AtlasChristmas.starSegments+AtlasChristmas.candleCount*32)u;
            uint flake = local/18u, edge = local%18u, spoke = edge/3u, twig = edge%3u;
            float n = float(flake)+salt;
            float depth = festiveRandom(n+19.0);
            float fall = fract(festiveRandom(n+2.0)-time*(.011+.014*depth));
            float2 centre = float2((festiveRandom(n+7.0)*2.0-1.0)*u.viewport.z,
                                   (1.0-fall)*2.12-1.06);
            centre.x += .035*sin(time*.52+n);
            float radius = .009+.015*depth;
            float angle = float(spoke)*1.0471975512+time*(.07+.11*depth)+n;
            float2 arm = float2(cos(angle),sin(angle))*radius;
            if (twig == 0u) { a = centre; b = centre+arm; }
            else {
                a = centre+arm*.58;
                b = a+rotate(arm*.33,twig == 1u ? 2.2 : -2.2);
            }
            float2 treeLocal = (centre-u.treeFrame.xy)/u.treeFrame.z;
            // Keep flakes in the surrounding scene, including the margins
            // beside and above the branches, without obscuring the fill.
            float outside = abs(treeLocal.x)-treeWidth(treeLocal.y);
            float mask = (treeLocal.y < -.99 || treeLocal.y > .69) ? 1.0 : smoothstep(.02,.075,outside);
            energy = (.038+.065*depth)*mask*smoothstep(0.0,.05,fall)*(1.0-smoothstep(.95,1.0,fall));
            hue = .57; white = .88; accent = .3;
        }
        return Segment{float4(a,b),float4(hue,energy*u.christmas.x,accent,white)};
    }
    Segment atlasSegment(uint i,constant Uniforms &u) {
        uint count = uint(u.style.w)*8u;
        uint figureCount = count*uint(u.weave.x);
        if (i >= figureCount) return christmasDecoration(i-figureCount,u);
        uint layer = i/count, sampleIndex = i%count;
        float phi = float(sampleIndex)/float(count)*6.28318530718;
        float next = float(sampleIndex+1u)/float(count)*6.28318530718;
        float2 before = u.clock.x == 1.0 ? float2(0) : figure(phi,layer,u);
        float2 after = u.clock.x == 1.0 ? float2(0) : figure(next,layer,u);
        float q = layer == 0u ? 0.0 : float(layer-1u)/(u.weave.x-2.0);
        float hue = fract(float(sampleIndex)/float(count)+u.tint.x+q*0.08);
        // Two broad, slowly travelling light accents add depth to the same
        // geometry. Their phases remain shared and continuous across the curve.
        float accent = pow(0.5+0.5*cos(phi*2.0-u.phase.w*4.0),8.0);
        float energy = layer == 0u ? 0.11 : 0.25/(u.weave.x-1.0);
        // A densely folded dendrite accumulates more overlapping trails.
        float snow = mix(u.sourceShape.x == 10.0 ? 1.0 : 0.0,u.targetShape.x == 10.0 ? 1.0 : 0.0,u.morph.x);
        energy *= mix(1.0,layer == 0u ? 0.72 : 0.50,snow);
        if (u.clock.x > 0.0) {
            // At zero blend these are the original contiguous segments.
            // As the clock forms, each group pulls toward one distinct stroke.
            uint slots = u.clock.y > .5 ? 88u : 30u;
            uint slot = sampleIndex*slots/count;
            uint start = (slot*count+slots-1u)/slots;
            uint end = ((slot+1u)*count+slots-1u)/slots;
            float local = float(sampleIndex-start)/float(end-start);
            float following = float(sampleIndex+1u-start)/float(end-start);
            ClockStroke stroke = clockStroke(slot,u);
            before = mix(before,clockPoint(stroke,local,slot,layer,q,u),u.clock.x);
            after = mix(after,clockPoint(stroke,following,slot,layer,q,u),u.clock.x);
            float clockEnergy = layer == 0u ? .17 : .22/(u.weave.x-1.0);
            // Luminous packets travel along neighboring filaments at
            // slightly different phases without moving or widening them.
            float phase = u.clock.w+u.morph.z;
            float charge = pow(.5+.5*cos(phase*10.0-float(slot)*.47-local*6.2831853-q*1.8),4.0);
            float spark = pow(.5+.5*cos(phase*23.0+float(slot)*1.37-local*12.566371-q*4.1),7.0);
            float pulse = .73+.51*charge+.26*spark;
            energy = mix(energy,clockEnergy*stroke.visible*pulse,u.clock.x);
            accent = mix(accent,max(accent,.84*charge+.16*spark),u.clock.x);
        }
        if (u.christmas.x > 0.0) {
            before = mix(before,treePoint(phi,layer,u),u.christmas.x);
            after = mix(after,treePoint(next,layer,u),u.christmas.x);
            float shimmer = pow(.5+.5*sin(phi*31.0-u.christmas.y*1.8+q*4.0),4.0);
            float treeEnergy = layer == 0u ? .10 : (layer<=3u ? .035*(.65+.85*shimmer) :
                              (layer>=10u ? .029 : .034)*(.8+.2*sin(phi*3.0+u.christmas.y*.6+q*4.0)));
            energy = mix(energy,treeEnergy,u.christmas.x);
            float along = phi/6.28318530718*15.0;
            bool trunk = layer>=10u || (layer==0u && along>=6.0 && along<=9.0);
            float treeHue = trunk ? .075+.015*sin(phi*2.0+u.christmas.y*.25) : .30+.075*sin(phi*.7+q*2.0+u.christmas.y*.025);
            hue = mix(hue,treeHue,u.christmas.x);
        }
        float edgeHalo = layer<=3u ? -u.christmas.x : 0.0;
        return Segment{float4(before,after),float4(hue,energy,accent,edgeHalo)};
    }
    float trailDuration(constant Uniforms &u) {
        float trail = mix(u.style.y,min(u.style.y,.25),u.clock.x);
        trail = mix(trail,min(trail,.08),u.christmas.x);
        return trail;
    }
    float3 bloomSample(float3 light) {
        float peak = max(light.r,max(light.g,light.b));
        return light*max(peak-0.11,0.0)/max(peak,0.0001);
    }
    constant float bloomWeights[] = {0.22702703,0.19459459,0.12162162,0.05405405,0.01621622};
    float3 toneMap(float3 light) {
        // Compress the peak once for all three channels so bright colors retain
        // their ratios instead of independently clipping toward white.
        float peak = max(light.r,max(light.g,light.b));
        float mapped = clamp((peak*(2.51*peak+0.03))/(peak*(2.43*peak+0.59)+0.14),0.0,1.0);
        return light*(mapped/max(peak,0.0001));
    }
    float3 linearToSRGB(float3 color) {
        return mix(color*12.92,1.055*pow(color,float3(1.0/2.4))-0.055,step(float3(0.0031308),color));
    }
    float4 displayLight(float3 history,float3 nearLight,float3 farLight,constant Uniforms &u) {
        float3 light = history+u.tint.z*(nearLight*1.8+farLight*0.55);
        return float4(linearToSRGB(toneMap(light*u.tint.y)),1);
    }
    struct AtlasVertex { float4 position; float2 local; float segmentLength; };
    AtlasVertex lineQuad(uint v,Segment s,constant Uniforms &u) {
        const float2 corners[] = {float2(0,-1),float2(1,-1),float2(0,1),
                                  float2(0,1),float2(1,-1),float2(1,1)};
        float2 a = s.endpoints.xy*u.viewport.y*0.5 + u.viewport.xy*0.5;
        float2 b = s.endpoints.zw*u.viewport.y*0.5 + u.viewport.xy*0.5;
        float2 d = b-a;
        float len = max(length(d),0.001);
        float2 direction = d/len;
        float2 normal = float2(-direction.y,direction.x);
        float edgeGlow = clamp(-s.appearance.w,0.0,1.0)*u.tint.z;
        float extent = max(1.5,u.style.x*2.0)+6.0*edgeGlow;
        float2 c = corners[v];
        float longitudinal = mix(-extent,len+extent,c.x);
        float2 pixel = a+direction*longitudinal+normal*c.y*extent;
        return AtlasVertex{float4(pixel/u.viewport.xy*float2(2,-2)+float2(-1,1),0,1),
                           float2(longitudinal,c.y*extent),len};
    }
    float3 rainbow(float hue) {
        float3 rgb = clamp(abs(fract(hue+float3(0,2.0/3.0,1.0/3.0))*6.0-3.0)-1.0,0.0,1.0);
        return mix(float3(0.16),rgb,0.84);
    }
    float4 shadeLine(float2 local,float segmentLength,float4 appearance,float lineWidth,float glow) {
        float distance = abs(local.y);
        float radius = lineWidth*0.5;
        float core = 1.0-smoothstep(max(0.0,radius-0.55),radius+0.55,distance);
        float hotRadius = radius*0.35;
        float hot = 1.0-smoothstep(max(0.0,hotRadius-0.4),hotRadius+0.4,distance);
        // Adjacent butt-ended segments share a one-pixel coverage ramp. This
        // avoids bright beads at their joins while keeping subpixel lines smooth.
        float along = clamp(min(local.x+0.5,segmentLength-local.x+0.5),0.0,1.0);
        float whiteness = appearance.w<0.0 ? max(0.0,-appearance.w-1.0) : appearance.w;
        float edgeGlow = clamp(-appearance.w,0.0,1.0)*glow;
        float3 color = mix(rainbow(appearance.x),float3(.87,.94,1),whiteness);
        float3 body = color*core*1.8;
        float3 centre = mix(color,float3(1),0.58)*hot*(0.25+appearance.z*0.45);
        float3 halo = color*.10*edgeGlow*exp(-distance*distance/9.68);
        return float4((body+centre+halo)*appearance.y*along,0);
    }
    """
}
