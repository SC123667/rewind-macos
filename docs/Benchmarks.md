# Rewind 1.2.0 measurement notes

Use `./script/benchmark.sh --stress --million` on macOS with the command-line tools. The following is one arm64 run on an M4 Max with macOS 26.3.1 and an external SSD. Disk caching, Git layout, compiler and concurrent load affect these results.

```text
Initial 10,000 small UTF-8 files 1815.04 ms
Single-file event, 20 samples, median 1.88 ms, p95 1.99 ms
Full validation scan 415.75 ms
Insert 10,000 synthetic frames, one path, 100 distinct contents 87.57 ms
Reopen 10,000 frames in a fresh History 71.12 ms
First content search 7.87 ms
Indexed search 4.04 ms
Mixed 10k paths x 10k seeded history reopen 90.35 ms
Mixed first search 553.70 ms
Mixed indexed search 74.38 ms
Mixed event p95 4.19 ms, full tree verified
50,000 frames single path reopen 349.41 ms
50,000 frames single path search 25.50 ms
100,000 frames single path reopen 701.68 ms
100,000 frames single path search 41.27 ms
1,000,000 frames single path reopen 7129.04 ms
1,000,000 frames single path search 329.15 ms
```

Event timing starts when a path reaches the engine. macOS event delivery, timer delays and UI rendering are separate. The first history cycles through 100 contents of one file. The mixed fixture seeds SQLite deltas over 43 changing files on a 10,000-file base, exercises real captures, then verifies the final tree against a full scan. Seeding bypasses the normal recording path. These results cannot predict the cost of changing every file in every frame. Git worktrees and packed refs can require launching Git.

The native rendering check selects entry 5,001 of 10,000 and verifies the diff. It measures neither animation smoothness nor sustained responsiveness.

## Background sampling

On arm64, `./script/soak.sh 65` ran for 65.0 seconds on ten synthetic single-file projects. All 83 rounds including the baseline passed, for 830 comparisons against the latest recorded hash. Peak sampled RSS reached 146.8 MiB. Each round waits for recording. Rapid saves can coalesce. This is a short integration check. A 72-hour run on another build cannot establish 1.2 stability.

A separate hidden sample app averaged 0.087% CPU and 141.4 MiB RSS over 15 samples two seconds apart, starting five seconds after launch. The prior 1.1 run averaged 133.8 MiB. Other processes were active. Repeat before inferring a trend.

## Interpretation

The prior single-path 100,000-frame search took 464.67 ms. This run took 41.27 ms. The mixed event p95 rose from 3.86 to 4.19 ms. The million-frame test cycles through 200 contents of one path. Reopening still loads the history and took 7.13 seconds. Recording and archive limits still apply. This experiment does not certify a million-file project.

Open goals include 100 MiB idle memory, 1.5 seconds for first capture, 300 ms for a full scan and 400 ms for 100,000-frame reopening. Repeat on physical Intel hardware, a clean macOS 15 system and a removable disk across sleep and remount.
