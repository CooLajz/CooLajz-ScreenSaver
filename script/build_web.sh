#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${ATLAS_SWIFT_SDK:?Nastavte cestu k adresáři wasm32-unknown-wasip1 ze Swift SDK.}"
: "${ATLAS_WASI_CLANG:?Nastavte cestu k clang++ z WASI SDK.}"
if [[ -f .openai/hosting.json ]]; then
    output_dir=dist
else
    output_dir=web/atlas-sites/dist
fi
mkdir -p .build/web "$output_dir"
resources="$ATLAS_SWIFT_SDK/swift.xctoolchain/usr/lib/swift_static"
sysroot="$ATLAS_SWIFT_SDK/WASI.sdk"
"${ATLAS_SWIFTC:-swiftc}" -frontend -emit-object -parse-as-library -whole-module-optimization -Osize \
    -module-name AtlasCore -module-cache-path "$PWD/.build/web/modules" \
    -target wasm32-unknown-wasip1 -sdk "$sysroot" -resource-dir "$resources" \
    Sources/AtlasCore/Atlas{Field,Journey,Scenes,Settings}.swift Sources/Web/AtlasWasm.swift -o .build/web/AtlasCore.o
"$ATLAS_WASI_CLANG" --target=wasm32-unknown-wasip1 --sysroot="$sysroot" -mexec-model=reactor \
    .build/web/AtlasCore.o -L"$resources/wasi" -lswiftCore -lswift_Concurrency -lswift_StringProcessing \
    -Wl,--strip-all,--export=atlas_reset,--export=atlas_configure,--export=atlas_frame \
    -Wl,--export=atlas_show_clock,--export=atlas_show_christmas,--export=atlas_elapsed,--export=atlas_shape_elapsed \
    -o "$output_dir/atlas.wasm"
"${ATLAS_SWIFTC:-swiftc}" -O -module-cache-path "$PWD/.build/web/host-modules" \
    Sources/AtlasCore/Atlas{Field,Scenes,Settings,ShaderSource}.swift \
    Sources/Web/EmitShaders.swift -o .build/web/EmitShaders
.build/web/EmitShaders | python3 script/build_web_shaders.py "$output_dir/atlas-shader.js"
