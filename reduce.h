// Copyright (c) 2026 Peter Fors
// SPDX-License-Identifier: MIT

// [=]===^=[ compare ]==========================================================================[=]
static int32_t compare(void) {
	enum placement { SHARED, COPY, SAME, NONE, NEIGHBOR };
	char *names[] = {
		[SHARED] = "shared",
		[COPY] = "copy",
		[SAME] = "same",
		[NONE] = "none",
#ifdef ASSEMBLY
		[NEIGHBOR] = "neighbor",
#endif
	};
	uintptr_t address = 0;
	uint32_t count = sizeof(names) / sizeof(*names);
	printf("round,case,before,control,a1,b1,a2,b2,relative1_pct,relative2_pct,episode,switches,train_ms,reset,reset_control\n");

	for(uint32_t round = 0; round < 6; ++round) {
		for(uint32_t i = 0; i < count; ++i) {
			enum placement id = round & 1 ? count - 1 - i : i;
			void *library = NULL;
			convert_ascii = NULL;

			if(id == SHARED || id == COPY || id == NEIGHBOR) {
				library = dlmopen(LM_ID_NEWLM, id == COPY ? LIBRARY "-copy.so" : LIBRARY ".so", RTLD_NOW | RTLD_LOCAL);

				if(!library) {
					fprintf(stderr, "dlmopen: %s\n", dlerror());
					return EXIT_FAILURE;

				}

				convert_ascii = dlsym(library, id == NEIGHBOR ? "neighbor" : SYMBOL);

				if(!convert_ascii) {
					fprintf(stderr, "dlsym: %s\n", dlerror());
					dlclose(library);
					return EXIT_FAILURE;

				}

				uintptr_t base = (uintptr_t)convert_ascii - (id == NEIGHBOR ? 2048 : 0);

				if(address && address != base) {
					fprintf(stderr, "Trainer base moved from %p to %p\n", (void *)address, (void *)base);
					dlclose(library);
					return EXIT_FAILURE;

				}

				address = base;

			} else if(id == SAME) {
				convert_ascii = CONVERT;

			}

			pause_trial();
			measure(128);
			struct point before = sample_pair();
			uint64_t start = timestamp();

			if(convert_ascii) {
				for(uint32_t pass = 0; pass < PASSES; ++pass) {
					train(pass);

				}
			}

			uint64_t stop = timestamp();
			struct point first = sample_pair();
			struct point second = sample_pair();
			pause_trial();
			measure(128);
			struct point reset = sample_pair();
			double base = before.aligned / before.shifted;
			double one = (first.aligned / first.shifted) / base;
			double two = (second.aligned / second.shifted) / base;
			printf("%u,%s,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%.3f,%.3f,%u,%ju,%.3f,%.2f,%.2f\n", round, names[id], before.aligned, before.shifted, first.aligned, first.shifted, second.aligned, second.shifted, 100 * (one - 1), 100 * (two - 1), (uint32_t)(one >= 1.10 && two >= 1.10), (uintmax_t)(second.switches - before.switches), (stop - start) / 1e6, reset.aligned, reset.shifted);

			if(library && dlclose(library)) {
				fprintf(stderr, "dlclose: %s\n", dlerror());
				return EXIT_FAILURE;

			}
		}
	}

	return EXIT_SUCCESS;

}
