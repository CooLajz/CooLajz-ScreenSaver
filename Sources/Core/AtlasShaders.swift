import Foundation

enum AtlasShaders {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;
    """ + "\n" + AtlasShaderSource.source + "\n" + """
    float2 teleportPoint(float2 p,uint layer,float q,constant Uniforms &u,constant float4 *power,bool echo) {
        float2 source = power[0].xy;
        float2 target = power[1].xy;
        float progress = power[0].z;
        if (progress<0.0) return p+source*power[0].w;
        if (echo) return p+target;
        // Neighboring filaments arrive at different times: a fine stretched
        // veil joins the two places while a faint destination appears first.
        float arrival = smoothstep(.16+.27*q,.66+.24*q,progress);
        float wave = sin(progress*3.14159265);
        float2 offset = float2(.018*sin(p.y*18.0+q*7.0+progress*17.0),
                               .035*sin(p.x*12.0+q*8.0-progress*21.0))*wave;
        return p+(mix(source,target,arrival)+offset)*power[0].w;
    }
    kernel void advance(device Segment *segments [[buffer(0)]],
                        constant Uniforms &u [[buffer(1)]],
                        constant float4 *power [[buffer(2)]],uint i [[thread_position_in_grid]]) {
        uint figureCount = uint(u.style.w)*8u*uint(u.weave.x);
        uint count = figureCount+(u.christmas.x > 0.0 ? \(AtlasChristmas.decorationCount)u : 0u);
        bool echo = power[1].z > .5 && i>=figureCount;
        if (i < (power[1].z>.5 ? figureCount*2u : count)) {
            uint index = echo ? i-figureCount : i;
            Segment segment = atlasSegment(index,u);
            if (power[0].w>0.0 && index<figureCount) {
                uint layer = index/(uint(u.style.w)*8u);
                float q = float(layer)/max(1.0,u.weave.x-1.0);
                segment.endpoints = float4(teleportPoint(segment.endpoints.xy,layer,q,u,power,echo),
                                           teleportPoint(segment.endpoints.zw,layer,q,u,power,echo));
                if (echo) {
                    float progress = power[0].z;
                    segment.appearance.y *= .18*smoothstep(.12,.38,progress)*(1.0-smoothstep(.66,.95,progress));
                }
            }
            segments[i] = segment;
        }
    }

    struct FullOut { float4 position [[position]]; float2 uv; };
    vertex FullOut fullVertex(uint i [[vertex_id]]) {
        float2 p = float2(float((i << 1) & 2),float(i & 2));
        return {float4(p*float2(2,-2)+float2(-1,1),0,1),p};
    }
    fragment float4 fadeFragment(FullOut in [[stage_in]], texture2d<float> history [[texture(0)]],
                                 constant Uniforms &u [[buffer(0)]]) {
        constexpr sampler s(filter::nearest);
        float3 old = history.sample(s,in.uv).rgb;
        float trail = trailDuration(u);
        return float4(old * exp(-u.viewport.w/trail),1);
    }
    fragment float4 bloomExtract(FullOut in [[stage_in]], texture2d<float> history [[texture(0)]]) {
        constexpr sampler s(filter::linear,address::clamp_to_edge);
        float2 pixel = 1.0/float2(history.get_width(),history.get_height());
        float3 light = 0;
        for (int y=-1; y<=1; y+=2) { for (int x=-1; x<=1; x+=2) {
            float3 sample = history.sample(s,in.uv+float2(x,y)*pixel).rgb;
            light += bloomSample(sample);
        } }
        return float4(light*0.25,1);
    }
    fragment float4 bloomBlur(FullOut in [[stage_in]], texture2d<float> source [[texture(0)]],
                               constant float2 &step [[buffer(0)]]) {
        constexpr sampler s(filter::linear,address::clamp_to_edge);
        float3 sum = source.sample(s,in.uv).rgb*bloomWeights[0];
        for (int i=1; i<5; ++i) {
            sum += (source.sample(s,in.uv+step*float(i)).rgb
                  + source.sample(s,in.uv-step*float(i)).rgb)*bloomWeights[i];
        }
        return float4(sum,1);
    }
    fragment float4 displayFragment(FullOut in [[stage_in]], texture2d<float> history [[texture(0)]],
                                      texture2d<float> nearLight [[texture(1)]],
                                      texture2d<float> farLight [[texture(2)]],
                                      constant Uniforms &u [[buffer(0)]]) {
        constexpr sampler s(filter::linear,address::clamp_to_edge);
        return displayLight(history.sample(s,in.uv).rgb, nearLight.sample(s,in.uv).rgb,
                            farLight.sample(s,in.uv).rgb, u);
    }

    struct LineOut {
        float4 position [[position]];
        float2 local;
        float length [[flat]];
        float4 appearance [[flat]];
    };
    vertex LineOut lineVertex(uint v [[vertex_id]], uint i [[instance_id]],
                               device const Segment *segments [[buffer(0)]],
                               constant Uniforms &u [[buffer(1)]]) {
        Segment s = segments[i];
        AtlasVertex vtx = lineQuad(v,s,u);
        return {vtx.position,vtx.local,vtx.segmentLength,s.appearance};
    }
    fragment float4 lineFragment(LineOut in [[stage_in]], constant Uniforms &u [[buffer(0)]],
                                 constant float &energyGain [[buffer(1)]]) {
        float4 light = shadeLine(in.local,in.length,in.appearance,u.style.x,u.tint.z);
        return float4(light.rgb*energyGain,light.a);
    }
    """
}
