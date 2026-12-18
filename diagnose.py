#!/usr/bin/env python3
# Copyright (c) 2026 Peter Fors
# SPDX-License-Identifier: MIT

import csv
import os
from pathlib import Path
from statistics import median
import subprocess
import sys


def diagnose():
	binary = Path(__file__).resolve().parent / "build" / "reduce"
	controls = ("copy", "neighbor", "none")
	cases = ("shared", "same", *controls)
	retained = {name: 0 for name in cases}
	hits = {name: 0 for name in cases}
	shared = {False: [], True: []}
	excluded = 0
	launches = 0
	env = dict(os.environ, LC_ALL="C")

	for _ in range(10):
		run = subprocess.run([binary], stdout=subprocess.PIPE, text=True, check=True, env=env)
		previous = hits["shared"]

		for row in csv.DictReader(run.stdout.splitlines()):
			if int(row["switches"]):
				excluded += 1
				continue

			name = row["case"]
			episode = bool(int(row["episode"]))
			retained[name] += 1
			hits[name] += episode

			if name == "shared":
				shared[episode].append(row)

		launches += hits["shared"] > previous

	print("AVX2 memory dependency diagnostic")
	print(f"Shared episodes in {launches}/10 launches")
	print(f"Trials excluded for context switches: {excluded}")
	print("\nQualifying / retained trials")

	for name in cases:
		print(f"  {name:<10} {hits[name]}/{retained[name]}")

	for episode, label in ((True, "qualifying"), (False, "below criterion")):
		rows = shared[episode]

		if rows:
			print(f"\nShared, {label} ({len(rows)} trials, medians)")
			print("ns/call        Before   Pair 1   Pair 2    Sleep")

			for placement, fields in (("Original", ("before", "a1", "a2", "reset")), ("Shifted", ("control", "b1", "b2", "reset_control"))):
				values = [median(float(row[field]) for row in rows) for field in fields]
				print(f"{placement:<12}" + "".join(f"{value:9.2f}" for value in values))

			change = median(float(row["relative2_pct"]) for row in rows)
			print(f"Relative change in pair 2: {change:+.2f}%")

	if not retained["shared"] or any(not retained[name] or hits[name] for name in controls):
		print("\nRESULT: Inconclusive measurements")
	elif hits["shared"]:
		print("\nRESULT: Slowdown reproduced")
	else:
		print("\nRESULT: No slowdown observed")


if __name__ == "__main__":
	try:
		diagnose()
	except FileNotFoundError:
		sys.exit("Build the AVX2 test with ./build.sh reduce first.")
	except subprocess.CalledProcessError as error:
		sys.exit(f"AVX2 test failed (status {error.returncode}).")
