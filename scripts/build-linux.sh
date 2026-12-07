#!/bin/bash
# Builds one Linux x86-64 variant of whisper.cpp and packages it as
# whisper-<tag>-linux-<variant>.tar.gz in the current directory.
#
#   scripts/build-linux.sh cpu    <tag> <source>
#   scripts/build-linux.sh vulkan <tag> <source>
#   scripts/build-linux.sh rocm   <tag> <source> <gfx-target>   (ROCm under $ROCM_PATH)
#
# Backends load at runtime (GGML_BACKEND_DL), and the CPU backend ships one library per
# x86-64 feature level, so one build runs on any x86-64 CPU at its best level.
set -euo pipefail

kind=$1
tag=$2
source=$(realpath "$3")
target=${4:-}

flags=(
    -G Ninja
    -DCMAKE_BUILD_TYPE=Release
    -DBUILD_SHARED_LIBS=ON
    -DGGML_NATIVE=OFF
    -DGGML_BACKEND_DL=ON
    -DGGML_CPU_ALL_VARIANTS=ON
    -DWHISPER_BUILD_EXAMPLES=ON
    -DWHISPER_BUILD_SERVER=ON
    -DWHISPER_BUILD_TESTS=OFF
    -DWHISPER_SDL2=OFF
)
case "$kind" in
    cpu)
        name="whisper-$tag-linux-cpu-x86_64"
        ;;
    vulkan)
        name="whisper-$tag-linux-vulkan-x86_64"
        flags+=(-DGGML_VULKAN=ON)
        ;;
    rocm)
        [ -n "$target" ] || { echo "rocm needs a gfx target" >&2; exit 2; }
        : "${ROCM_PATH:?set ROCM_PATH to the extracted TheRock tarball}"
        name="whisper-$tag-linux-rocm-$target"
        case "$target" in
            gfx110X) gpu_targets="gfx1100;gfx1101;gfx1102" ;;
            gfx120X) gpu_targets="gfx1200;gfx1201" ;;
            *) gpu_targets="$target" ;;
        esac
        bitcode=$(find "$ROCM_PATH" -type d -name bitcode -print -quit)
        flags+=(
            -DGGML_HIP=ON
            -DGPU_TARGETS="$gpu_targets"
            -DCMAKE_C_COMPILER="$ROCM_PATH/llvm/bin/clang"
            -DCMAKE_CXX_COMPILER="$ROCM_PATH/llvm/bin/clang++"
            -DCMAKE_HIP_FLAGS="--rocm-path=$ROCM_PATH --rocm-device-lib-path=$bitcode"
            -DCMAKE_PREFIX_PATH="$ROCM_PATH"
        )
        ;;
    *)
        echo "unknown variant $kind" >&2
        exit 2
        ;;
esac

build=$(mktemp -d)
cmake -S "$source" -B "$build" "${flags[@]}"
cmake --build "$build" -j"$(nproc)" --target whisper-server whisper-cli

stage="$PWD/$name"
rm -rf "$stage"
mkdir -p "$stage/licenses"
cp -L "$build/bin/whisper-server" "$build/bin/whisper-cli" "$stage/"

# Every library of the build, as a real file under its SONAME (and the backends under the
# names ggml_backend_load_all looks for).
find "$build" -type f -name '*.so*' | while read -r library; do
    soname=$(objdump -p "$library" | awk '/SONAME/ { print $2 }')
    cp -L "$library" "$stage/${soname:-${library##*/}}"
done

if [ "$kind" = rocm ]; then
    # ROCm's own libraries, found from what the binaries and backends link, then the
    # kernel databases rocBLAS and hipBLASLt load by path next to their libraries.
    export LD_LIBRARY_PATH="$stage:$ROCM_PATH/lib:$ROCM_PATH/lib/llvm/lib:$ROCM_PATH/lib/rocm_sysdeps/lib"
    for pass in 1 2 3; do
        for binary in "$stage"/*; do
            [ -f "$binary" ] && file -b "$binary" | grep -q ELF || continue
            ldd "$binary" | awk '$3 ~ "^'"$ROCM_PATH"'" { print $3 }' | while read -r library; do
                soname=$(objdump -p "$library" | awk '/SONAME/ { print $2 }')
                [ -e "$stage/${soname:-${library##*/}}" ] || cp -L "$library" "$stage/${soname:-${library##*/}}"
            done
        done
    done
    for database in rocblas hipblaslt; do
        if [ -d "$ROCM_PATH/lib/$database/library" ]; then
            mkdir -p "$stage/$database"
            cp -rL "$ROCM_PATH/lib/$database/library" "$stage/$database/"
        fi
    done
    cp -L "$ROCM_PATH"/share/doc/*/LICENSE* "$stage/licenses/" 2>/dev/null || true
fi

for file in "$stage"/*; do
    [ -f "$file" ] && file -b "$file" | grep -q ELF || continue
    patchelf --set-rpath '$ORIGIN' "$file"
done
missing=$(cd "$stage" && for binary in whisper-server whisper-cli; do ldd "$binary" | grep 'not found' || true; done)
[ -z "$missing" ] || { echo "unresolved libraries:" >&2; echo "$missing" >&2; exit 1; }

cp "$source/LICENSE" "$stage/licenses/whisper.cpp.txt"
cp "$source/ggml/LICENSE" "$stage/licenses/ggml.txt" 2>/dev/null || true
tar --sort=name --owner=0 --group=0 --numeric-owner --mtime='2000-01-01' \
    -czf "$name.tar.gz" "$name"
sha256sum "$name.tar.gz"
