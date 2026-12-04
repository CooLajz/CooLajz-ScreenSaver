#!/usr/bin/env python3
"""Translate the common, explicitly typed shader functions to GLSL ES."""
import json
import re
import sys
from pathlib import Path

decoration_count = int(sys.stdin.readline())
source = sys.stdin.read()
for msl, glsl in {
    "float2": "vec2", "float3": "vec3", "float4": "vec4", "uint4": "uvec4",
    "atan2": "atan", "rsqrt": "inversesqrt", "constant": "const",
}.items():
    source = re.sub(rf"\b{msl}\b", glsl, source)
source = source.replace("const Uniforms &u", "in Uniforms u")
source = re.sub(r"\breturn (\w+)\{([^{}]+)\};", r"return \1(\2);", source)
source = re.sub(
    r"const (\w+) (\w+)\[\] = \{([^{}]+)\};",
    lambda m: f"const {m[1]} {m[2]}[] = {m[1]}[]({m[3]});",
    source,
)
target = Path(sys.argv[1])
target.write_text(
    "// Vygenerováno ze Sources/AtlasCore/AtlasShaderSource.swift.\n"
    f"export const decorationCount = {decoration_count};\n"
    f"export const atlasShader = {json.dumps(source)};\n",
    encoding="utf-8",
)
