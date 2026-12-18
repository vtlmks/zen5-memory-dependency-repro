# Zen 5 memory dependency reproducer

A 4 KiB UTF-16LE to UTF-8 conversion can stay slow after an unrelated ASCII conversion. This program runs the same simdutf 9.5.0 Haswell code on the same CJK input and output addresses before and after the ASCII workload. Shifting only the output by 128 bytes provides a control.

## Offline CPU diagnostic

To check for the same timing pattern without downloading simdutf, build the [standalone AVX2 loop](loops.S) and run the [diagnostic](diagnose.py) on one logical CPU. Replace 9 with an available CPU. This uses Linux x86-64, glibc, AVX2, Bash, GCC, Python 3 and taskset. It needs about 162 MiB of buffer space, normal scheduling and no elevated privileges or hardware counters.

```sh
./build.sh reduce
taskset -c 9 ./diagnose.py
```

The diagnostic runs ten fresh processes with six trials of each [placement](#reproduce-the-slowdown-without-simdutf) per process. A qualifying trial requires at least a 10% increase in the original-to-shifted time ratio over that trial's baseline in both post-training pairs. The summary uses the program's unrounded decision and excludes trials with a recorded thread context switch from the end of the baseline through the second pair.

* The verdict is **Inconclusive measurements** if any negative control qualifies or if the shared case or any negative control has no retained trials. The controls use a copied file, a neighboring loop or no training.
* **Slowdown reproduced** means at least one retained shared trial qualified with clean controls.
* **No slowdown observed** means no shared trial qualified with clean controls. The effect is intermittent and can depend on buffer placement. A slow baseline or a similar increase at both placements can hide the effect.

The same-entry case is reported separately. It can also reproduce the effect. The diagnostic prints medians for qualifying and remaining shared trials separately. The last column follows a requested 2 ms sleep and a shifted warmup. The program does not check for idle entry. Run `taskset -c 9 ./build/reduce` for the individual CSV rows from a single launch.

## Quick test

Use Linux x86-64 with glibc, AVX2, BMI1 and BMI2. The build needs Bash, GCC and G++ with C++17 support, curl, unzip and sha256sum. The first build downloads and verifies the [simdutf 9.5.0 release archive](https://github.com/simdutf/simdutf/releases/download/v9.5.0/singleheader.zip). An existing copy can be placed at `build/singleheader.zip`.

```sh
./build.sh
taskset -c 9 ./build/repro
```

Replace 9 with one available logical CPU. Use normal scheduling. The program needs about 162 MiB for its buffers and requires neither root nor performance counters. It leaves boost and SMT settings unchanged.

The ten rows show nanoseconds per conversion. Look for an increase in **both** aligned batches after training, a stable shifted control, and a return to the higher time when the output address moves back. One example from a Ryzen 9 9950X3D was

```text
trial   before   +128    after1   after2    +128   return   sleep   change
    2    288.0   289.3    326.6    334.7   284.6    337.0   288.1   +16.2%
```

The last column compares `after2` with `before`. Each batch averages 8,192 calls. The program requests a 2 ms sleep before each trial and before the final probe, then warms up with a shifted batch. Each trial uses its own baseline even if it starts slow. The final probe does not determine whether the trial is retained. The sleep column reports the subsequent aligned batch. The effect is intermittent. A fresh process can produce a different result.

## Measure onset and persistence

Pass a positive observation window in milliseconds. Each launch runs **two** trials, each with its own baseline and the full observation window after training. The summary goes to stderr. Redirect stdout to keep all timed pairs.

```sh
taskset -c 9 ./build/repro 5000 > timing.csv
```

* **Continuous** runs all 160 ASCII conversions without intervening probes. The first observation comes after training.
* **Sampled** measures an aligned and shifted pair every 16 ASCII conversions. Each step processes 64 MiB of input. The first post-training pair covers the 160-call boundary. The intermediate probes change the instruction stream and the time between training calls.

Both trials keep converting CJK during the observation window. The program buffers the pairs until after the post-sleep check. A pair took about 5 ms on the 9950X3D. A transition can occur between probes or within a batch.

`relative_pct` is 100 × ((aligned / shifted) / (before_aligned / before_shifted) − 1). Two consecutive pairs at or above +10% qualify as an episode, starting with the first pair. A single below-threshold pair ends the run. The summary reports the span from the start of the first qualifying pair through the end of the last, including any intervening training. **Still slow at cutoff** means the episode was ongoing at the final probe. The post-sleep pair is reported separately.

`start_ms` and `from_train_end_ms` use the beginning and end of training as their respective origins. `pair_ms` covers both batches. `switches` counts voluntary and involuntary thread context switches since the previous pair or the start of the baseline. `streak` is the current count of consecutive qualifying pairs. The clock is `CLOCK_MONOTONIC_RAW`. The timing threshold is separate from the hardware-counter criteria in the [original investigation](https://vtlmks.github.io/2026/11/29/zen-5-memory-dependency-state/). The program does not measure idle residency, sibling activity or host scheduling inside a VM.

## Observations

On a Ryzen 9 9950X3D with SMT and boost enabled, logical CPU 9 (sibling 25), performance governor, Linux 7.3.4 and GCC 16.2.0, two launches illustrate the range of outcomes.

| Trial | First slow pair | Observed span | Result |
| --- | ---: | ---: | --- |
| Continuous, 250 ms window | After 160 calls | 95.05 ms | Returned below threshold while probing |
| Sampled, 5,000 ms window | After 48 calls | 5,051.86 ms | Still slow at cutoff |

Neither trial recorded a thread context switch before the final sleep. In the shorter trial the aligned median went from 357.7 ns during the episode to 291.3 ns afterward. The corresponding shifted medians were 288.5 and 291.3 ns. In the longer trial all 970 post-training pairs qualified. The post-sleep ratio was within 0.4% of baseline. These examples come from separate launches and do not estimate how frequently the effect occurs.

## Workload

Both paths use the unmodified `simdutf_convert_utf16le_to_utf8` entry point. The build enables only the Haswell backend. A second glibc loader namespace gives the ASCII loop distinct instruction addresses. The trainer rotates through 16 buffers containing 4 MiB each of UTF-16LE ASCII, processing 640 MiB in total. The probe repeats U+65E5, U+672C and U+8A9E across 2,048 code units and produces 6,144 bytes.

The probe uses a 2 MiB aligned allocation and requests transparent huge pages. Its input starts at offset `0x240` and its output at 1 MiB plus `0x280` or `0x300`. This small reproducer leaves physical backing to Linux. The original experiment used a locked shared huge page.

## Reproduce the slowdown without simdutf

The AVX2 loop in [loops.S](loops.S) uses two constant inputs. Its build needs Linux x86-64, glibc, Bash, GCC and GNU cp. It runs offline. To repeat the same placement test with real conversions, build the comparison target too.

```sh
./build.sh reduce
taskset -c 9 ./build/reduce
taskset -c 9 ./build/reduce 5000

./build.sh compare
taskset -c 9 ./build/compare
```

Both paths in the assembly loop start with the same 32-byte load. The trainer reads repeated `0x4141` words and stores the low 16 bytes. The probe reads repeated `0x8000` words. It computes the stride as `(loaded_dword & 0x1000) | 12`. This always gives 12 for the fixture while keeping the stride dependent on the load. Three multiplies by one lengthen that dependency. Four overlapping 16-byte stores advance the pointer by 12 bytes each, so the final store touches four bytes beyond the 6,144-byte advance inside the private scratch buffer. The probe measures this access pattern and produces no UTF-8.

Without a time argument, both programs run six rounds, reversing case order each round. The probe stays put. Only the trainer changes.

| Case | Trainer placement |
| --- | --- |
| `shared` | Second mapping of the probe library at a different virtual address |
| `copy` | Byte-identical file with a different inode at the same trainer virtual address as `shared` |
| `same` | The probe's own entry point |
| `none` | Skip training |
| `neighbor` | Identical loop 2,048 bytes farther into the shared code page, assembly only |

[The harness](reduce.h) checks the trainer mapping address within each launch. Each row gives the baseline, two post-training pairs (`a1,b1` and `a2,b2`) and the post-sleep pair in ns/call, aligned first. Both relative changes must reach +10% for `episode=1`. The switch count covers the end of the baseline through the second post-training pair. A positive time argument selects the continuous and sampled timelines with the shared mapping.

### Placement results on Zen 5

On the 9950X3D with the settings above, ten launches of each program alternated, starting with the assembly version. One `neighbor` row recorded a thread context switch and was excluded. The counts show trials meeting the two-pair criterion. Trials within a launch share the same buffers and mappings for the probe.

| Probe | Shared | Copy | Same | No training | Neighbor |
| --- | ---: | ---: | ---: | ---: | ---: |
| AVX2 assembly | 55/60 | 0/60 | 17/60 | 0/60 | 0/59 |
| simdutf 9.5.0 | 54/60 | 0/60 | 54/60 | 0/60 | n/a |

Every launch of both programs had at least one episode with the shared mapping. The table below includes all 60 shared trials per program. Times are medians in ns/call. The last column is the median of the per-trial relative changes for the second pair.

| Probe | Aligned before → second | Shifted before → second | Aligned after sleep | Relative change |
| --- | ---: | ---: | ---: | ---: |
| AVX2 assembly | 107.6 → 149.2 | 105.2 → 104.9 | 107.4 | +35.2% |
| simdutf 9.5.0 | 291.2 → 339.6 | 291.8 → 288.6 | 291.6 | +17.9% |

In a separate continuous assembly run, all 2,374 pairs qualified over 5,001 ms with zero recorded thread context switches. The ratio returned to within 0.7% of baseline after the sleep.

Changing the trainer's backing file at the same virtual address eliminated the observed transfer in both programs. Moving the assembly trainer within the shared page also eliminated it. The two probes differ in how often training through the probe's own entry point works. These observations constrain which instruction locations interact. Timing alone does not identify a predictor or its indexing scheme.

## Testing changes to simdutf

For 16 nonsurrogate UTF-16 code units that each need three UTF-8 bytes, the stock Haswell converter still gets four output increments from table rows selected by the input. All four increments are 12 on this fixture. A fixed-width path can calculate the store addresses at offsets 0, 12, 24 and 36 and advance the pointer by 48 before the packed bytes are available.

Build the four libraries separately from the verified 9.5.0 archive. In addition to the simdutf build requirements, the variants need GNU patch. The [correctness check](check-variants.py) uses Python 3 and compares both byte orders against Python's UTF-8 encoding with guard pages after the input and output buffers.

```bash
set -eu
./build.sh compare
for variant in triplets fixed ahead; do
	./build.sh compare "$variant"
done
python3 check-variants.py
```

* [triplets](triplets.patch) removes the comment delimiters around the existing three-byte fast path. It uses two 256-bit shuffles and a fixed output advance.
* [fixed](fixed.patch) keeps the four table-driven shuffles and specializes only the store offsets and pointer advance for a zero mask.
* [ahead](ahead.patch) loads three vectors ahead in the steady state and retains the variable increments.

Run each build once per round, rotating the starting build. The output files contain the same columns as the placement comparison above.

```bash
set -eu
cpu=9
variants=(stock triplets fixed ahead)
for i in {0..9}; do
	for j in {0..3}; do
		name=${variants[(i+j)%4]}
		dir=build/$name
		if [[ $name == stock ]]; then
			dir=build
		fi
		taskset -c "$cpu" "$dir/compare" > "$name-$i.csv"
	done
done
```

In this separate series on the 9950X3D with GCC 16.2.0, boost enabled and CPU 9, all 960 trials were retained. No copied or untrained trial qualified.

| Build | Shared | Same entry |
| --- | ---: | ---: |
| Stock | 51/60 | 49/60 |
| Triplets | 0/60 | 0/60 |
| Fixed | 0/60 | 0/60 |
| Ahead | 0/60 | 0/60 |

Across all shared trials, the fast path reduced the median baseline time from 288.9 to 209.1 ns per conversion. With fixed offsets and the original shuffles the baseline was 268.3 ns. Recompilation also moves the input load, so these comparisons measure the effect of each build as a whole.

Inspect both placements in the read-ahead results. In one shared trial the original placement went from 287.27 to 329.85 ns per call, while the shifted placement went from 289.53 to 330.71 ns. Both increased by about 14% and the relative criterion missed the change.
