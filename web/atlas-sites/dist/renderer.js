import {header, geometry} from './shaders.js';

const fullVertex = `#version 300 es
precision highp float;
out vec2 uv;
void main() {
  vec2 p = vec2(float((gl_VertexID << 1) & 2), float(gl_VertexID & 2));
  uv = p;
  gl_Position = vec4(p*2.0-1.0, 0, 1);
}`;
const lineVertex = header + geometry + `
out vec2 local;
flat out float segmentLength;
flat out vec3 appearance;
void main() {
  uint count = uint(style.w)*8u;
  uint layer = uint(gl_InstanceID)/count;
  uint sampleIndex = uint(gl_InstanceID)%count;
  float phi = float(sampleIndex)/float(count)*6.28318530718;
  float next = float(sampleIndex+1u)/float(count)*6.28318530718;
  vec2 a = figure(phi,layer)*viewport.y*0.5 + viewport.xy*0.5;
  vec2 b = figure(next,layer)*viewport.y*0.5 + viewport.xy*0.5;
  float q = layer == 0u ? 0.0 : float(layer-1u)/(weave.x-2.0);
  float hue = fract(float(sampleIndex)/float(count)+tint.x+q*0.08);
  float accent = pow(0.5+0.5*cos(phi*2.0-phase.w*4.0),8.0);
  float energy = layer == 0u ? 0.11 : 0.25/(weave.x-1.0);
  float snow = mix(sourceShape.x == 10.0 ? 1.0 : 0.0, targetShape.x == 10.0 ? 1.0 : 0.0, morph.x);
  energy *= mix(1.0,layer == 0u ? 0.72 : 0.50,snow);
  // Energie je nezávislá na frekvenci obnovování obrazovky.
  energy *= viewport.w*30.0;
  vec2 d = b-a;
  float len = max(length(d),0.001);
  vec2 direction = d/len;
  vec2 normal = vec2(-direction.y,direction.x);
  float extent = max(1.5,style.x*2.0);
  const vec2 corners[6] = vec2[6](vec2(0,-1),vec2(1,-1),vec2(0,1),vec2(0,1),vec2(1,-1),vec2(1,1));
  vec2 corner = corners[gl_VertexID];
  float longitudinal = mix(-extent,len+extent,corner.x);
  vec2 pixel = a+direction*longitudinal+normal*corner.y*extent;
  gl_Position = vec4(pixel/viewport.xy*vec2(2,-2)+vec2(-1,1),0,1);
  local = vec2(longitudinal,corner.y*extent);
  segmentLength = len;
  appearance = vec3(hue,energy,accent);
}`;
const lineFragment = header + `
in vec2 local;
flat in float segmentLength;
flat in vec3 appearance;
out vec4 color;
void main() {
  float distance = abs(local.y), radius = style.x*0.5;
  float core = 1.0-smoothstep(max(0.0,radius-0.55),radius+0.55,distance);
  float hotRadius = radius*0.35;
  float hot = 1.0-smoothstep(max(0.0,hotRadius-0.4),hotRadius+0.4,distance);
  float along = clamp(min(local.x+0.5,segmentLength-local.x+0.5),0.0,1.0);
  vec3 rgb = clamp(abs(fract(appearance.x+vec3(0,2.0/3.0,1.0/3.0))*6.0-3.0)-1.0,0.0,1.0);
  rgb = mix(vec3(0.16),rgb,0.84);
  vec3 body = rgb*core*1.8;
  vec3 centre = mix(rgb,vec3(1),0.58)*hot*(0.25+appearance.z*0.45);
  color = vec4((body+centre)*appearance.y*along,0);
}`;
const fragmentHeader = `#version 300 es
precision highp float;
in vec2 uv;
uniform sampler2D source;
out vec4 color;
`;
const fadeFragment = fragmentHeader + `
uniform float decay;
uniform float quantization;
void main() { color = vec4(max(texture(source,uv).rgb*decay-quantization,vec3(0)),1); }`;
const extractFragment = fragmentHeader + `
void main() {
  vec2 pixel = 1.0/vec2(textureSize(source,0));
  vec3 light = vec3(0);
  for (int y=-1; y<=1; y+=2) { for (int x=-1; x<=1; x+=2) {
    vec3 sampleLight = texture(source,uv+vec2(x,y)*pixel).rgb;
    float peak = max(sampleLight.r,max(sampleLight.g,sampleLight.b));
    light += sampleLight*max(peak-0.11,0.0)/max(peak,0.0001);
  }}
  color = vec4(light*0.25,1);
}`;
const blurFragment = fragmentHeader + `
uniform vec2 stepSize;
void main() {
  const float weights[5] = float[5](0.22702703,0.19459459,0.12162162,0.05405405,0.01621622);
  vec3 sum = texture(source,uv).rgb*weights[0];
  for (int i=1; i<5; i++) {
    sum += (texture(source,uv+stepSize*float(i)).rgb+texture(source,uv-stepSize*float(i)).rgb)*weights[i];
  }
  color = vec4(sum,1);
}`;
const displayFragment = fragmentHeader + `
uniform sampler2D nearLight;
uniform sampler2D farLight;
uniform float glow;
uniform float luminosity;
void main() {
  vec3 light = (texture(source,uv).rgb+glow*(texture(nearLight,uv).rgb*1.8+texture(farLight,uv).rgb*0.55))*luminosity;
  float peak = max(light.r,max(light.g,light.b));
  float mapped = clamp((peak*(2.51*peak+0.03))/(peak*(2.43*peak+0.59)+0.14),0.0,1.0);
  vec3 linear = light*(mapped/max(peak,0.0001));
  vec3 srgb = mix(1.055*pow(linear,vec3(1.0/2.4))-0.055,linear*12.92,lessThanEqual(linear,vec3(0.0031308)));
  color = vec4(srgb,1);
}`;

export class AtlasRenderer {
  constructor(canvas) {
    const gl = canvas.getContext('webgl2', {alpha: false, antialias: false, depth: false, preserveDrawingBuffer: false});
    if (!gl) throw new Error('Pro vykreslení Atlasu povolte hardwarovou akceleraci v prohlížeči s podporou WebGL 2.');
    this.gl = gl;
    this.canvas = canvas;
    this.targets = [];
    this.frame = 0;
    // Poloviční float drží slabé stopy i HDR záři. Na slabších GPU lze použít RGBA8.
    this.hdr = Boolean(gl.getExtension('EXT_color_buffer_float') && gl.getExtension('EXT_float_blend'));
    this.lines = this.program(lineVertex, lineFragment);
    this.fade = this.program(fullVertex, fadeFragment);
    this.extract = this.program(fullVertex, extractFragment);
    this.blur = this.program(fullVertex, blurFragment);
    this.display = this.program(fullVertex, displayFragment);
    this.vao = gl.createVertexArray();
    gl.bindVertexArray(this.vao);
  }
  program(vertex, fragment) {
    const gl = this.gl, program = gl.createProgram();
    for (const [type, source] of [[gl.VERTEX_SHADER, vertex], [gl.FRAGMENT_SHADER, fragment]]) {
      const shader = gl.createShader(type);
      gl.shaderSource(shader, source);
      gl.compileShader(shader);
      if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) {
        const detail = gl.getShaderInfoLog(shader);
        gl.deleteShader(shader); gl.deleteProgram(program);
        throw new Error('Nepodařilo se připravit grafiku Atlasu. ' + detail);
      }
      gl.attachShader(program, shader);
      gl.deleteShader(shader);
    }
    gl.linkProgram(program);
    if (!gl.getProgramParameter(program, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(program));
    const locations = new Map();
    return {program, location: name => {
      if (!locations.has(name)) locations.set(name, gl.getUniformLocation(program, name));
      return locations.get(name);
    }};
  }
  target(width, height) {
    const gl = this.gl, texture = gl.createTexture(), buffer = gl.createFramebuffer();
    gl.bindTexture(gl.TEXTURE_2D, texture);
    gl.texImage2D(gl.TEXTURE_2D, 0, this.hdr ? gl.RGBA16F : gl.RGBA8, width, height, 0, gl.RGBA, this.hdr ? gl.HALF_FLOAT : gl.UNSIGNED_BYTE, null);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
    gl.bindFramebuffer(gl.FRAMEBUFFER, buffer);
    gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, texture, 0);
    if (gl.checkFramebufferStatus(gl.FRAMEBUFFER) !== gl.FRAMEBUFFER_COMPLETE) throw new Error('Grafická karta nepodporuje potřebnou obrazovou paměť.');
    gl.clearColor(0, 0, 0, 1); gl.clear(gl.COLOR_BUFFER_BIT);
    const target = {texture, buffer, width, height};
    this.targets.push(target);
    return target;
  }
  resize() {
    const gl = this.gl;
    const ratio = Math.min(window.devicePixelRatio || 1, 2);
    // Rozumné zatížení i na 4K TV. Poměr stran a geometrie zůstávají přesné.
    const scale = Math.min(ratio, Math.sqrt(2560*1440 / (innerWidth*innerHeight)), gl.getParameter(gl.MAX_TEXTURE_SIZE)/Math.max(innerWidth, innerHeight));
    const width = Math.max(1, Math.round(innerWidth*scale)), height = Math.max(1, Math.round(innerHeight*scale));
    if (width === this.canvas.width && height === this.canvas.height && this.targets.length) return false;
    for (const target of this.targets) { gl.deleteTexture(target.texture); gl.deleteFramebuffer(target.buffer); }
    this.targets = [];
    this.canvas.width = width; this.canvas.height = height;
    this.history = [this.target(width, height), this.target(width, height)];
    const w = Math.max(1, Math.ceil(width/4)), h = Math.max(1, Math.ceil(height/4));
    this.bloom = Array.from({length: 4}, () => this.target(w, h));
    this.frame = 0;
    return true;
  }
  clear() {
    const gl = this.gl;
    for (const target of this.targets) {
      gl.bindFramebuffer(gl.FRAMEBUFFER, target.buffer);
      gl.clearColor(0, 0, 0, 1); gl.clear(gl.COLOR_BUFFER_BIT);
    }
  }
  texture(program, name, target, unit) {
    const gl = this.gl;
    gl.activeTexture(gl.TEXTURE0 + unit);
    gl.bindTexture(gl.TEXTURE_2D, target.texture);
    gl.uniform1i(program.location(name), unit);
  }
  pass(program, source, target, configure = () => {}) {
    const gl = this.gl;
    gl.bindFramebuffer(gl.FRAMEBUFFER, target?.buffer ?? null);
    gl.viewport(0, 0, target?.width ?? this.canvas.width, target?.height ?? this.canvas.height);
    gl.useProgram(program.program);
    gl.disable(gl.BLEND);
    this.texture(program, 'source', source, 0);
    configure();
    gl.drawArrays(gl.TRIANGLES, 0, 3);
  }
  render(uniforms, advance = true) {
    const gl = this.gl;
    let history = this.history[this.frame % 2];
    if (advance) {
      const destination = this.history[(this.frame + 1) % 2];
      this.pass(this.fade, history, destination, () => {
        gl.uniform1f(this.fade.location('decay'), Math.exp(-uniforms.viewport[3]/uniforms.style[1]));
        // RGBA8 musí dojít až k černé i přes zaokrouhlování při ukládání.
        gl.uniform1f(this.fade.location('quantization'), this.hdr ? 0 : 0.5/255);
      });
      gl.useProgram(this.lines.program);
      for (const [name, value] of Object.entries(uniforms)) gl.uniform4fv(this.lines.location(name), value);
      gl.enable(gl.BLEND);
      gl.blendEquation(gl.FUNC_ADD);
      gl.blendFunc(gl.ONE, gl.ONE);
      gl.drawArraysInstanced(gl.TRIANGLES, 0, 6, 96*8*14);
      gl.disable(gl.BLEND);
      this.frame++;
      history = destination;
    }
    const [extracted, temporary, near, far] = this.bloom;
    if (uniforms.tint[2] > 0) {
      this.pass(this.extract, history, extracted);
      const blur = (source, target, x, y) => this.pass(this.blur, source, target,
        () => gl.uniform2f(this.blur.location('stepSize'), x/near.width, y/near.height));
      blur(extracted, temporary, 0.85, 0); blur(temporary, near, 0, 0.85);
      blur(near, temporary, 2.55, 0); blur(temporary, far, 0, 2.55);
    }
    this.pass(this.display, history, null, () => {
      this.texture(this.display, 'nearLight', near, 1);
      this.texture(this.display, 'farLight', far, 2);
      gl.uniform1f(this.display.location('glow'), uniforms.tint[2]);
      gl.uniform1f(this.display.location('luminosity'), uniforms.tint[1]);
    });
  }
}
