# Copyright (c) 2026 Peter Fors
# SPDX-License-Identifier: MIT

.intel_syntax noprefix
.text
.balign 4096
.macro kernel name
.globl \name
.type \name, @function
\name:
	lea r9, [rdi+rsi*2]
	mov rsi, rdi
	mov rdi, rdx
	vpcmpeqd ymm2, ymm2, ymm2
	vpsllw ymm2, ymm2, 15
	jmp .Lload\@
.balign 64
.Lwide\@:
	add rsi, 32
	# The fixed probe words leave bit 12 clear. Keep the output stride dependent on the load.
	vmovd eax, xmm0
	and eax, 0x1000
	or eax, 12
	imul eax, eax, 1
	imul eax, eax, 1
	imul eax, eax, 1
	.rept 4
	vmovdqu [rdx], xmm0
	add rdx, rax
	.endr
	cmp rsi, r9
	je .Ldone\@
	jmp .Lload\@
# Match the input load offset of the GCC 16.2 Haswell loop.
.org \name + 0x2dc, 0x90
.Lload\@:
	vmovdqu ymm0, [rsi]
	vptest ymm0, ymm2
	jne .Lwide\@
	add rsi, 32
	mov rax, r9
	add rdx, 16
	sub rax, rsi
	vmovdqu [rdx-16], xmm0
	cmp rax, 0
	jg .Lload\@
.Ldone\@:
	vzeroupper
	mov rax, rdx
	sub rax, rdi
	ret
.size \name, .-\name
.endm
kernel workload
.balign 2048
kernel neighbor
.section .note.GNU-stack,"",@progbits
