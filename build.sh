#!/bin/bash
# Copyright (c) 2026 Peter Fors
# SPDX-License-Identifier: MIT

set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build

if [[ ${1:-} == reduce ]]; then
	"${CC:-gcc}" -nostdlib -shared -fPIC loops.S -o build/libloops.so
	cp --reflink=never build/libloops.so build/libloops-copy.so
	"${CC:-gcc}" -std=c99 -O2 -Wall -Wextra -Werror -fno-pie -no-pie -DREDUCE -DASSEMBLY repro.c -Lbuild '-Wl,-rpath,$ORIGIN' -lloops -ldl -o build/reduce
	exit
fi

if [[ ! -f build/singleheader.zip ]]; then
	curl -fsSL --retry 2 https://github.com/simdutf/simdutf/releases/download/v9.5.0/singleheader.zip -o build/download.zip
	mv build/download.zip build/singleheader.zip
fi

printf '%s\n' '8f18779b5605ab3ce2f8e4a1abb409c64253f22403207732365e305d0d6e8025  build/singleheader.zip' | sha256sum -c
out=build
if [[ ${1:-} == compare && -n ${2:-} ]]; then
	case "$2" in
		triplets|fixed|ahead) out="build/$2" ;;
		*) exit 1 ;;
	esac
	mkdir -p "$out"
fi
unzip -ojq build/singleheader.zip simdutf.cpp simdutf.h simdutf_c.h -d "$out"
if [[ $out != build ]]; then
	patch -F0 "$out/simdutf.cpp" < "$2.patch"
fi
"${CXX:-g++}" -std=c++17 -O3 -DNDEBUG -fPIC -shared -fno-semantic-interposition -DSIMDUTF_IMPLEMENTATION_ICELAKE=0 -DSIMDUTF_IMPLEMENTATION_WESTMERE=0 -DSIMDUTF_IMPLEMENTATION_FALLBACK=0 -DSIMDUTF_USE_STATIC_INITIALIZATION=1 "$out/simdutf.cpp" -o "$out/libsimdutf.so"
"${CC:-gcc}" -std=c99 -O2 -Wall -Wextra -Werror -fno-pie -no-pie -I"$out" repro.c -L"$out" '-Wl,-rpath,$ORIGIN' -lsimdutf -ldl -o "$out/repro"

if [[ ${1:-} == compare ]]; then
	cp --reflink=never "$out/libsimdutf.so" "$out/libsimdutf-copy.so"
	"${CC:-gcc}" -std=c99 -O2 -Wall -Wextra -Werror -fno-pie -no-pie -DREDUCE -I"$out" repro.c -L"$out" '-Wl,-rpath,$ORIGIN' -lsimdutf -ldl -o "$out/compare"
fi
