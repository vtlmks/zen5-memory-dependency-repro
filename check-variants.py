#!/usr/bin/env python3
# Copyright (c) 2026 Peter Fors
# SPDX-License-Identifier: MIT

import ctypes as c
import mmap
from pathlib import Path


def cases():
	yield ("\u65e5\u672c\u8a9e" * 683)[:2048]
	for length in range(1, 162):
		for pattern in ("A", "\u0800\ud7ff\ue000\uffff", "\u007f\u0080\u07ff\u0800\ufeff", "\U00010000\U0010ffffa"):
			yield (pattern * length)[:length]
	for position in range(129):
		for middle in ("\ud800", "\udfff", "\U0001f600", "\ud800\ud800", "\udfff\ud800"):
			yield "\u8000" * position + middle + "\u8001" * (128 - position)
	for position in range(1, 129):
		yield "\u8000" * position + "\ud800"


def guarded_buffer():
	size = 2 * mmap.PAGESIZE
	buffer = mmap.mmap(-1, size + mmap.PAGESIZE)
	end = c.addressof(c.c_char.from_buffer(buffer)) + size
	libc = c.CDLL(None, use_errno=True)
	if libc.mprotect(c.c_void_p(end), mmap.PAGESIZE, 0):
		raise OSError(c.get_errno(), "mprotect")
	return buffer, end


source, source_end = guarded_buffer()
target, target_end = guarded_buffer()
for name in ("", "triplets", "fixed", "ahead"):
	library = c.CDLL(str(Path("build", name, "libsimdutf.so").resolve()))
	for endian in ("le", "be"):
		convert = getattr(library, f"simdutf_convert_utf16{endian}_to_utf8")
		convert.argtypes = [c.c_void_p, c.c_size_t, c.c_void_p]
		convert.restype = c.c_size_t
		for number, text in enumerate(cases(), 1):
			data = text.encode("utf-16" + endian, "surrogatepass")
			units = len(data) // 2
			try:
				expected = text.encode("utf-8")
			except UnicodeEncodeError:
				expected = b""
			capacity = len(expected) or 3 * units
			inptr = source_end - len(data)
			outptr = target_end - capacity
			c.memmove(inptr, data, len(data))
			c.memset(outptr - 16, 0xa5, capacity + 16)
			written = convert(inptr, units, outptr)
			if written != len(expected) or c.string_at(outptr, written) != expected or c.string_at(outptr - 16, 16) != b"\xa5" * 16:
				raise ValueError(name, endian, number, units, written)
		print(name or "stock", endian, number, "passed")
source.close()
target.close()
