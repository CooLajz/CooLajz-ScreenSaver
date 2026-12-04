// Geometrie převedená z AtlasShaders.swift. Copyright 2026 CooLajz, MIT.
export const header = '#version 300 es\nprecision highp float;\nprecision highp int;\nuniform vec4 viewport;\nuniform vec4 style;\nuniform vec4 phase;\nuniform vec4 sourceShape;\nuniform vec4 targetShape;\nuniform vec4 sourceFrame;\nuniform vec4 targetFrame;\nuniform vec4 morph;\nuniform vec4 weave;\nuniform vec4 harmonicsA;\nuniform vec4 harmonicsB;\nuniform vec4 weights;\nuniform vec4 detail;\nuniform vec4 orbit;\nuniform vec4 layoutFrame;\nuniform vec4 tint;\n';
export const geometry = `const vec2 snowflakeArm[19] = vec2[19](vec2(0.1,-0.05773502691896258),vec2(0.41,-0.055),vec2(0.66,-0.3),vec2(0.7,-0.27),vec2(0.54,-0.048),vec2(0.73,-0.033),vec2(0.88,-0.16),vec2(0.91,-0.13),vec2(0.83,-0.028),vec2(1.0,0.0),vec2(0.83,0.028),vec2(0.91,0.13),vec2(0.88,0.16),vec2(0.73,0.033),vec2(0.54,0.048),vec2(0.7,0.27),vec2(0.66,0.3),vec2(0.41,0.055),vec2(0.1,0.05773502691896258));
vec2 rotate(vec2 p,float angle) {
    return vec2(p.x*cos(angle)-p.y*sin(angle),p.x*sin(angle)+p.y*cos(angle));
}
bool isOpen(vec4 shape) { return shape.x == 9.0 || shape.x == 13.0; }
vec2 outline(float angle,vec4 shape,float tiltPhase) {
    int kind = int(shape.x);
    vec2 unit = vec2(cos(angle),sin(angle));
    if (kind == 5) {
        vec2 p = vec2(unit.x,shape.z*sin(2.0*angle)*(1.0+shape.y*unit.x));
        return vec2(p.x*cos(shape.w)-p.y*sin(shape.w),p.x*sin(shape.w)+p.y*cos(shape.w));
    }
    if (kind == 10) {
        const uint count = 18u;
        float ring = fract(angle/6.28318530718)*6.0;
        uint sector = min(5u,uint(ring));
        float along = (ring-float(sector))*float(count);
        uint edge = min(count-1u,uint(along));
        vec2 p = mix(snowflakeArm[edge],snowflakeArm[edge+1u],along-float(edge));
        p.y *= 1.0-(1.0-shape.z)*clamp((p.x-0.10)*4.0,0.0,1.0);
        return rotate(p,float(sector)*1.0471975512+shape.w);
    }
    if (kind == 11) {
        float a = angle*shape.y, b = 2.0*angle;
        float r = 0.68+shape.z*cos(a), tilt = 0.54+0.48*sin(tiltPhase+shape.w);
        return vec2(r*cos(b),r*sin(b)*cos(tilt)+shape.z*sin(a)*sin(tilt));
    }
    if (kind == 12) {
        float y = (13.0*unit.x-5.0*cos(2.0*angle)-2.0*cos(3.0*angle)-cos(4.0*angle)+2.0)/16.0;
        return vec2(-unit.y*unit.y*unit.y*shape.z,y);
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
vec2 harmonicField(float phi,float q,vec4 frequencies) {
    vec3 phases = vec3(phase.x,phase.z,detail.x);
    vec2 p = vec2(0);
    for (uint j=0u; j<3u; ++j) {
        float k = frequencies[j];
        float twist = q*phase.y*(1.0+0.4*float(j))+sin(q*3.14159265359)*0.25*sin(detail.x+float(j)*1.0471975512);
        float phaseOrder = frequencies.w*(k>1.0 ? 1.0 : -1.0);
        float a = k*phi+phaseOrder*(phases[j]+twist);
        p += vec2(cos(a),sin(a))*weights[j];
    }
    return p;
}
vec2 mappedFilament(vec2 z,vec2 base,float full,float q,float scale,float excursion,
                      uint layer,vec4 shape,vec4 frame,float phase) {
    if (isOpen(shape)) {
        float s = full/3.14159265359-1.0;
        vec2 drift = (z-base)*0.12;
        float spread = layer == 0u ? 0.0 : (q-0.5)*(0.15+0.19*excursion);
        vec2 raw;
        if (shape.x == 9.0) {
            raw = vec2(s,shape.z*sin(3.14159265359*s)+0.10*sin(6.28318530718*s-phase)+spread);
        } else {
            float r = mix(shape.z,1.0,(s+1.0)*0.5);
            float angle = full*shape.y+shape.w+0.32*sin(phase);
            raw = vec2(r*cos(angle),r*sin(angle)+spread);
        }
        return (raw+drift)*frame.xy+frame.zw;
    }
    float r = length(z);
    float exterior = 1.07+0.20*q+0.90*r;
    float radius = mix(r*scale,exterior,excursion);
    float excess = max(0.0,radius-1.0);
    radius = radius<=1.0 ? radius : 1.0+excess*inversesqrt(1.0+excess*excess/0.16);
    vec2 raw = outline(atan(z.y,z.x),shape,phase)*radius;
    return raw*frame.xy+frame.zw;
}
vec2 figure(float full,uint layer) {
    float openness = (isOpen(sourceShape) ? 1.0-morph.x : 0.0)+(isOpen(targetShape) ? morph.x : 0.0);
    float phi = mix(full,3.14159265359,0.18*openness);
    float q = layer == 0u ? 0.0 : float(layer-1u)/(weave.x-2.0);
    float influence = layer == 0u ? 0.0 : weave.y+weave.z*pow(q,detail.w);
    float scale = layer == 0u ? 1.0 : detail.y-(detail.y-detail.z)*pow(q,weave.w);
    float excursion = layer == 0u ? 0.0 : clamp(orbit.x+orbit.y*(2.0*q-1.0)+orbit.z*sin(q*3.14159265359),0.0,1.0);
    excursion = excursion*excursion*excursion*(excursion*(excursion*6.0-15.0)+10.0);
    vec2 base = vec2(cos(phi),sin(phi));
    vec2 z = base;
    if (layer != 0u) {
        vec2 secondary = mix(harmonicField(phi,q,harmonicsA),harmonicField(phi,q,harmonicsB),weights.w);
        z = z*(1.0-influence)+secondary*influence;
    }
    vec2 a = mappedFilament(z,base,full,q,scale,excursion,layer,sourceShape,sourceFrame,phase.w);
    vec2 b = mappedFilament(z,base,full,q,scale,excursion,layer,targetShape,targetFrame,phase.w);
    return rotate(mix(a,b,morph.x),layoutFrame.y)*layoutFrame.x;
}`;
