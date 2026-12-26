struct Glyph {
    @builtin(position) clip: vec4f,
    @location(0) uv: vec2f,
    @location(1) tint: vec4f,
}
@group(0) @binding(1) var sheet: texture_2d<f32>;
@group(0) @binding(2) var linearTap: sampler;
@vertex fn visor(@location(0) xyuv: vec4f,@location(1) tone: vec4f) -> Glyph {
    return Glyph(vec4f(xyuv.xy,0.,1.),xyuv.zw,tone);
}
@fragment fn ink(in: Glyph) -> @location(0) vec4f {
    let coverage = textureSample(sheet,linearTap,in.uv).r;
    let a = select(1.,coverage,in.uv.x>=0.);
    return vec4f(in.tint.rgb,in.tint.a*a);
}
