set -x
mkdir -p /build/output/src /build/cpp-work
read -r target_files < /build/target
for f in $target_files; do
    test -f "$f"
    mkdir -p "/build/output/src/$(dirname "$f")"
    cp "$f" "/build/output/src/$f"
done
if test -f /build/deps.tar.gz; then
    mkdir -p /build/deps
    tar -xzf /build/deps.tar.gz -C /build/deps
fi
mode="archive"
if test -s /build/module; then
    read -r mode < /build/module
fi
case "$mode" in
    botan_ffi)
        python3 ./configure.py --cc=gcc --minimized-build --enable-modules=ffi,aes --disable-shared-library --no-install-python-module --build-targets=static
        make -j2 libbotan-3.a
        cp libbotan-3.a /build/output/libbotan-3.a
        cp -RL build/include /build/output/include
        test -s /build/output/libbotan-3.a
        ;;
    wasmtime_cpp)
        mkdir -p /build/cpp-work/include/wasmtime
        sed 's/#cmakedefine/#define/g' crates/c-api/include/wasmtime/conf.h.in > /build/cpp-work/include/wasmtime/conf.h
        cat > /build/cpp-work/check.cc <<'CPP'
#include <wasmtime/val.hh>
int main() { return 0; }
CPP
        g++ -std=c++17 -fsyntax-only -I /build/cpp-work/include -I crates/c-api/include /build/cpp-work/check.cc
        cp -R /build/cpp-work/include /build/output/gen-include
        tar -czf /build/output/cpp-sources.tar.gz -C /build/output/src .
        test -s /build/output/cpp-sources.tar.gz
        ;;
    harfbuzz_wasm)
        cat > /build/cpp-work/check.cc <<'CPP'
#define HAVE_WASM 1
#define HB_NO_MT 1
#include "hb-wasm-api.cc"
#include "hb-wasm-api-list.hh"
const void* vb_anchor = (const void*)_hb_wasm_native_symbols;
CPP
        g++ -std=c++17 -c -I /build/deps/include -I src /build/cpp-work/check.cc -o /build/output/hb_wasm_check.o
        test -s /build/output/hb_wasm_check.o
        ;;
    notepadnext_lua)
        mkdir -p /build/cpp-work/lua-obj
        for cfile in thirdparty/lua/src/*.c; do
            base=$(basename "$cfile")
            case "$base" in
                lua.c|luac.c) continue ;;
            esac
            gcc -O2 -fPIC -I thirdparty/lua/src -c "$cfile" -o "/build/cpp-work/lua-obj/${base}.o"
        done
        QT6_CFLAGS="$(pkg-config --cflags Qt6Core)"
        # shellcheck disable=SC2086
        g++ -std=c++20 -O2 -fPIC $QT6_CFLAGS -I thirdparty/lua/src -I src -c src/LuaState.cpp -o /build/cpp-work/LuaState.o
        ar rcs /build/output/libluastate.a /build/cpp-work/LuaState.o /build/cpp-work/lua-obj/*.o
        test -s /build/output/libluastate.a
        ;;
    wamr_iwasm)
        cmake -S product-mini/platforms/linux -B /build/cpp-work/build -G Ninja \
            -DWAMR_BUILD_INTERP=1 -DWAMR_BUILD_FAST_INTERP=0 -DWAMR_BUILD_AOT=0 -DWAMR_BUILD_JIT=0 \
            -DWAMR_BUILD_LIBC_WASI=1 -DWAMR_BUILD_SIMD=0 -DWAMR_DISABLE_HW_BOUND_CHECK=1
        cmake --build /build/cpp-work/build -j2
        cp /build/cpp-work/build/iwasm /build/output/iwasm
        test -x /build/output/iwasm
        ;;
    wamr_uvwasi)
        cmake -S product-mini/platforms/linux -B /build/cpp-work/build -G Ninja \
            -DWAMR_BUILD_INTERP=1 -DWAMR_BUILD_FAST_INTERP=0 -DWAMR_BUILD_AOT=0 -DWAMR_BUILD_JIT=0 \
            -DWAMR_BUILD_LIBC_WASI=1 -DWAMR_BUILD_LIBC_UVWASI=1 -DWAMR_BUILD_SIMD=0 -DWAMR_DISABLE_HW_BOUND_CHECK=1 \
            -DFETCHCONTENT_FULLY_DISCONNECTED=ON \
            -DFETCHCONTENT_SOURCE_DIR_LIBUV=/build/deps/libuv \
            -DFETCHCONTENT_SOURCE_DIR_UVWASI=/build/deps/uvwasi
        cmake --build /build/cpp-work/build -j2
        cp /build/cpp-work/build/iwasm /build/output/iwasm
        test -x /build/output/iwasm
        ;;
    *)
        tar -czf /build/output/cpp-sources.tar.gz -C /build/output/src .
        test -s /build/output/cpp-sources.tar.gz
        ;;
esac
