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
unzip -ojq build/singleheader.zip simdutf.cpp simdutf.h simdutf_c.h -d build
"${CXX:-g++}" -std=c++17 -O3 -DNDEBUG -fPIC -shared -fno-semantic-interposition -DSIMDUTF_IMPLEMENTATION_ICELAKE=0 -DSIMDUTF_IMPLEMENTATION_WESTMERE=0 -DSIMDUTF_IMPLEMENTATION_FALLBACK=0 -DSIMDUTF_USE_STATIC_INITIALIZATION=1 build/simdutf.cpp -o build/libsimdutf.so
"${CC:-gcc}" -std=c99 -O2 -Wall -Wextra -Werror -fno-pie -no-pie -Ibuild repro.c -Lbuild '-Wl,-rpath,$ORIGIN' -lsimdutf -ldl -o build/repro

if [[ ${1:-} == compare ]]; then
	cp --reflink=never build/libsimdutf.so build/libsimdutf-copy.so
	"${CC:-gcc}" -std=c99 -O2 -Wall -Wextra -Werror -fno-pie -no-pie -DREDUCE -Ibuild repro.c -Lbuild '-Wl,-rpath,$ORIGIN' -lsimdutf -ldl -o build/compare
fi
