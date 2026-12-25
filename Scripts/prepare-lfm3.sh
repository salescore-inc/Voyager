#!/bin/bash
# Build the private Metal worker and populate the LFM3-VL-2B snapshots.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cache="$HOME/.cache/huggingface/hub"
case "${1:---lfm3}" in
    --lfm3|--lfm3-vl)
        model=LFM3-VL-2B
        target=1add221a5ea6c047fcf1eaaf2d247939d7cf8849
        draft=029d22bdaef815fd6ec44e9a6b01521b947a1729
        files=("$model-QAD-Q4_0.gguf" "mmproj-$model-F16.gguf")
        ;;
    *) echo 'Usage: prepare-lfm3.sh [--lfm3 | --lfm3-vl]' >&2; exit 64 ;;
esac
[[ $(uname -sm) == 'Darwin arm64' ]] || { echo 'Apple silicon required' >&2; exit 1; }
for tool in cmake ninja; do command -v "$tool" >/dev/null || { echo "Missing $tool" >&2; exit 1; }; done
if [[ ${VOYAGER_WORKER_ONLY:-0} != 1 ]]; then
    hf download "LiquidAI/$model-GGUF" "${files[@]}" --revision "$target" --cache-dir "$cache" >&2
    hf download "LiquidAI/$model-DFlash2-GGUF" "$model-DFlash2-Q4_0.gguf" --revision "$draft" --cache-dir "$cache" >&2
fi

# llama.cpp v1.2.0. The worker links server-context directly and opens no HTTP port.
revision=7b923e60af99239b876f33c192b736623ab573cf
key=$(cat "$0" "$root/Scripts/LFM3/"{CMakeLists.txt,worker.cpp} | shasum -a 256 | cut -c1-16)
build_dir="${VOYAGER_BUILD_DIR:-$root/.build}"
runtime="$build_dir/lfm3-$key"
if [[ ! -d "$runtime" ]]; then
    mkdir -p "$build_dir"
    scratch="$(mktemp -d "$build_dir/lfm3-build.XXXXXX")"
    trap 'rm -rf "$scratch"' EXIT
    cd "$scratch"
    curl -fsSL --proto '=https' --proto-redir '=https' "https://codeload.github.com/ggml-org/llama.cpp/tar.gz/$revision" -o source.tgz
    echo 'f9de435f3b356d0be32198a3db551c100dcf2f6a4c85afb9c0f69a986a422fc0  source.tgz' | shasum -a 256 -c - >&2
    mkdir engine runtime
    tar xzf source.tgz --strip-components=1 -C engine
    cp -R "$root/Scripts/LFM3" engine/voyager-lfm3
    printf '\nadd_subdirectory(voyager-lfm3)\n' >> engine/CMakeLists.txt
    cmake -S engine -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF \
        -DGGML_METAL=ON -DGGML_METAL_EMBED_LIBRARY=ON -DLLAMA_BUILD_TESTS=OFF \
        -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_OPENSSL=OFF -DLLAMA_CURL=OFF -DLLAMA_BUILD_UI=OFF >&2
    cmake --build build --target voyager-lfm3 -j 8 >&2
    cp build/bin/voyager-lfm3 engine/LICENSE runtime/
    codesign --force --sign - --identifier voyager.lfm3 runtime/voyager-lfm3 >&2
    (cd runtime && shasum -a 256 voyager-lfm3 > worker.sha256)
    mv runtime "$runtime"
fi
(cd "$runtime" && codesign --verify voyager-lfm3 && shasum -a 256 -c worker.sha256 >&2)
printf '%s\n' "$runtime"
