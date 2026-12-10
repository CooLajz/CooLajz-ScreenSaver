import {atlasShader, decorationCount} from './atlas-shader.js';

const header = `#version 300 es
precision highp float;
precision highp int;
` + atlasShader + `
uniform Uniforms u;
`;

const fullVertex = `#version 300 es
precision highp float;
out vec2 uv;
void main() {
  vec2 p = vec2(float((gl_VertexID << 1) & 2), float(gl_VertexID & 2));
  uv = p;
  gl_Position = vec4(p*2.0-1.0, 0, 1);
}`;
const lineVertex = header + `
out vec2 local;
flat out float segmentLength;
flat out vec4 appearance;
uniform float deposition;
void main() {
  Segment segment = atlasSegment(uint(gl_InstanceID),u);
  AtlasVertex vertex = lineQuad(uint(gl_VertexID),segment,u);
  gl_Position = vertex.position;
  local = vertex.local;
  segmentLength = vertex.segmentLength;
  appearance = segment.appearance;
  appearance.y *= deposition;
}`;
const lineFragment = header + `
in vec2 local;
flat in float segmentLength;
flat in vec4 appearance;
out vec4 color;
void main() {
  color = shadeLine(local,segmentLength,appearance,u.style.x,u.tint.z);
}`;
const fragmentHeader = `#version 300 es
precision highp float;
in vec2 uv;
uniform sampler2D source;
out vec4 color;
`;
const sharedFragmentHeader = header + fragmentHeader.slice(fragmentHeader.indexOf('in vec2 uv;'));
const fadeFragment = sharedFragmentHeader + `
uniform float quantization;
uniform highp uint roundingFrame;
void main() {
  vec3 light = texture(source,uv).rgb*exp(-u.viewport.w/trailDuration(u));
  if (quantization > 0.0) {
    // Unbiased stochastic rounding: expected retained light follows elapsed
    // time at every refresh rate, including sub-LSB decay close to black.
    uint h = uint(gl_FragCoord.x)*1973u ^ uint(gl_FragCoord.y)*9277u ^ roundingFrame*26699u;
    h = (h ^ (h>>16u))*2246822519u;
    h = (h ^ (h>>13u))*3266489917u;
    h ^= h>>16u;
    float threshold = float(h>>8u)*(1.0/16777216.0);
    light = floor(clamp(light,vec3(0),vec3(1))*255.0+threshold)/255.0;
  }
  color = vec4(light,1);
}`;
const extractFragment = sharedFragmentHeader + `
void main() {
  vec2 pixel = 1.0/vec2(textureSize(source,0));
  vec3 light = vec3(0);
  for (int y=-1; y<=1; y+=2) { for (int x=-1; x<=1; x+=2) {
    vec3 sampleLight = texture(source,uv+vec2(x,y)*pixel).rgb;
    light += bloomSample(sampleLight);
  }}
  color = vec4(light*0.25,1);
}`;
const blurFragment = sharedFragmentHeader + `
uniform vec2 stepSize;
void main() {
  vec3 sum = texture(source,uv).rgb*bloomWeights[0];
  for (int i=1; i<5; i++) {
    sum += (texture(source,uv+stepSize*float(i)).rgb+texture(source,uv-stepSize*float(i)).rgb)*bloomWeights[i];
  }
  color = vec4(sum,1);
}`;
const displayFragment = sharedFragmentHeader + `
uniform sampler2D nearLight;
uniform sampler2D farLight;
void main() {
  color = displayLight(texture(source,uv).rgb,texture(nearLight,uv).rgb,texture(farLight,uv).rgb,u);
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
    if (!this.hdr) gl.disable(gl.DITHER); // The fallback explicitly rounds its history.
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
  uniforms(program, values) {
    for (const [name, value] of Object.entries(values)) {
      const location = program.location('u.' + name);
      if (value instanceof Uint32Array) this.gl.uniform4uiv(location, value);
      else this.gl.uniform4fv(location, value);
    }
  }
  render(uniforms, advance = true) {
    const gl = this.gl;
    let history = this.history[this.frame % 2];
    if (advance) {
      const destination = this.history[(this.frame + 1) % 2];
      this.pass(this.fade, history, destination, () => {
        this.uniforms(this.fade, uniforms);
        gl.uniform1f(this.fade.location('quantization'), this.hdr ? 0 : 1);
        gl.uniform1ui(this.fade.location('roundingFrame'), this.frame >>> 0);
      });
      gl.useProgram(this.lines.program);
      this.uniforms(this.lines, uniforms);
      gl.uniform1f(this.lines.location('deposition'), (uniforms.viewport[3] || 1/30)*30);
      gl.enable(gl.BLEND);
      gl.blendEquation(gl.FUNC_ADD);
      gl.blendFunc(gl.ONE, gl.ONE);
      gl.drawArraysInstanced(gl.TRIANGLES, 0, 6, uniforms.style[3]*8*uniforms.weave[0]+(uniforms.christmas[0] > 0 ? decorationCount : 0));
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
      this.uniforms(this.display, uniforms);
    });
  }
}
