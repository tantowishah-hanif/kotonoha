---
status: accepted (2026-11-16): steps 0–3 implemented and measured (see "Results"). Step 4 is measured; the model choice is the user's and Haiku 5.5 stays until then.
---

# Faster AI i+1 example: finish at the result, a pre-started Claude Code, a measured model choice

The i+1 example takes a median 1.5–1.9 s, occasionally 4–6 s (mvp-plan.md). We measured where the time goes on
2026-11-15. The measurements used the app's exact `claude -p` arguments: Haiku 5.5, `--effort low`, and 4,716 Known
words, which is about 20.5k system-prompt tokens. There were 33 calls, run from a script outside the app.

| Stage | Time | Notes |
|---|---|---|
| spawn → CLI `init` event | 0.24–0.5 s | Claude Code's own startup, every call |
| `init` → `message_start` | ~1.0 s | CLI request plus time to first token. The prompt cache works (20.5k tokens read, ~800 written per call) |
| Haiku thinking | +2–4 s in ~22% of calls | Word-dependent (遷移 thought 5 times out of 5). `MAX_THINKING_TOKENS=0`, `alwaysThinkingEnabled:false` and `CLAUDE_CODE_DISABLE_THINKING=1` don't stop it |
| example line complete → `result` event | ~0.2 s | TRANSLATION and HINT lines |
| `result` → process exit | 0.25–1.8 s | **The app waits for this.** `ai` stays `.running` until exit, so `canAdd` (which checks `isAIRunning`) keeps Add disabled and "AI is writing an example…" stays on screen |
| API spikes | +1.7–3.2 s in 3 of 36 calls | Server side; not addressed here |

Alternatives measured in the same session:

- **Haiku 4.5** never thought (0 of 6 calls; median 1.46 s, max 1.63 s). Its sentences were plainer: for 遷移 it
  wrote 「システムの遷移について説明します」, where Haiku 5.5 wrote 「ファイルを開くと、次の画面に遷移します」. It accepts
  `--effort low`.
- **A pre-started process** waiting on stdin (`--input-format stream-json`) reached `init` 0.03 s after the Word was
  sent, instead of 0.24–0.5 s. An idle one uses ~207 MB of memory and no CPU.
- **A random 1,000-word subset of the Known words** saved only ~0.1 s to first token, and leaves fewer words to
  build an i+1 sentence from.

## Decision

Each step ships and is measured on its own, in this order.

### Step 0: the benchmark first

The benchmark (see "Measuring before and after") lands before any speed change, so the baseline and every step are
measured with the same harness.

### Step 1: finish at `result`, not at process exit (no trade-off)

- `ClaudeCodeClient.enrich`: on `.final`, yield the complete Enrichment, then `continuation.finish()` and return.
  The existing `onTermination` terminates the process. Keep `check(await process.exit())` only for a stream that
  ends without a `result` line (crash, logged out).
- `ClaudeCodeClient.explain` → `call()`: read `process.lines()` and return at the first line that parses as a
  `"type":"result"` object (reuse `result(from:)`), then terminate. Today `output()` reads to EOF, so the exit
  delay also delays the Ask AI answer itself. `run()` stays as it is for `locate()` and `isLoggedIn()`.
- ~~`PanelModel.enrich`, retry loop: break out at once when the example line is rejected.~~ Implemented, measured
  and reverted (5988752): Haiku sometimes rejects its own first sentence and writes a corrected EXAMPLE line later
  in the same reply (遷移: 3 of 10 raw replies, 移行 first, then 遷移). Breaking threw the correction away, and 遷移
  failed 6 of 10 times instead of 2. The whole reply is read; a rejected call still ends at its result line, so
  the retry waits for no process exit.

Expected: Add is enabled 0.25–1.8 s sooner. The example itself appears no sooner.

### Step 2: one pre-started `claude` while a panel is open (~0.25–0.5 s per call)

Every enrich call uses `--input-format stream-json`, with no prompt argument. The prompt goes to stdin as one line:
`{"type":"user","message":{"role":"user","content":…}}`. A cold call launches and sends at once; a warm call
was launched earlier and sends now. Both use the same code path.

- `ChildProcess`:
  - `init(…, input: Bool = false)`. With `input`, stdin is a `Pipe` whose write end has
    `fcntl(fd, F_SETNOSIGPIPE, 1)`, so writing to a child that already exited can't kill the app with SIGPIPE.
  - `launch()`: `start()` becomes idempotent and public; `lines()`/`output()` call it.
  - The timeout timer moves from `start()` to the first `lines()`/`output()`, so it times the call, not the idle
    wait.
  - `send(_:)` writes and ignores write errors; stdout and the exit status decide the outcome. stdin is not closed:
    the process is terminated at `result` (step 1).
  - `isAlive`: not exited and not terminated. It is also true before the launch finishes, because `prepareEnrich`
    launches the process detached.
- `ClaudeCodeClient`:
  - `Prepared` (process, executable, system prompt, launch time) and `prepareEnrich(knownWords:)`. Nothing about
    any Word is sent until a message is written; the Known-word system prompt only goes out with that message. The
    launch runs detached, not on the main actor: endpoint security can hold the first launch of a new Claude Code
    version for seconds, and the caller is the panel opening.
  - `enrich(…, prepared:)` uses `prepared` only if it is alive, was launched for the same executable, its system
    prompt equals the current `iPlusOneSystem(knownWords:)`, and it is under 10 minutes old. Otherwise it terminates
    `prepared` and launches a fresh process.
- A new `ClaudePrewarmer` (`@MainActor final class` in `Explanation/`), owned by `AppState` and shared by all
  panels, keeps at most one idle process. `warm(client:knownWords:)` does nothing if a live, matching one exists.
  `take()` hands it over if it is still usable. `stop()` terminates it.
- Wiring:
  - `PanelModel.open(with:)` calls `warm` when AI is on and `app.claude` is set.
  - Each enrich attempt calls `take`, passes the result to `client.enrich(prepared:)`, then calls `warm` for the
    next call (next word, Regenerate, entry switch, retry).
  - `AppDelegate.windowWillClose` calls `stop()` when the last panel closes; turning AI off stops it too. If the
    app quits, the child gets EOF on stdin and exits.

The first ⌥Space lookup after the panel opens gains nothing, because its process starts at the same moment. Typing,
the next copied word (a new panel opens on top of the old one), Regenerate, entry switches and the retry gain the
CLI startup.

### Step 3: done time in the E2E report

`scripts/e2e_check.py` also prints the median and max of `aiDoneMs`, next to `aiExampleMs`. `E2E.swift` already
records it. Step 1 shows up in done time, not in example time.

### Step 4: Haiku 4.5 or 5.5, decided from a side-by-side

Run the benchmark with `ExplanationPrompt.enrichModel = "claude-haiku-5-5"` and then `"claude-haiku-4-5"`, and run
`scripts/e2e.sh on` once with each. The output is a table of word × model with time and sentence. The user picks
from the sentences and the numbers, and the constant is set to match. There is no runtime model setting.

## Measuring before and after

Repeat the same lookups many times, average them, and compare the averages with an error margin. One run of a
handful of words can't separate a 0.3 s gain from API noise: about 1 in 5 calls thinks for 2–4 s, and about 1 in 12
hits an API spike.

**Harness.** A new opt-in suite `Tests/KotonohaTests/Live/AILatencyBenchmark.swift` runs only with
`KOTONOHA_BENCH=1`. It is separate from `KOTONOHA_LIVE` because it makes ~50 Claude calls per run (10 words × 5 rounds, plus a warm-up).

- Fixed list of 10 dictionary words: 共有, 確認, 対応, 了解, 検討, 稟議, 生物, 野, 見積もり, 遷移 (遷移 reliably
  triggers thinking).
- Real dictionary, real Claude Code, and the real Known words from `KnownWordsCache.load()`. AI on, History off
  (`testSettings()`), so no answer is reused.
- One shared `AppState` and a fresh `PanelModel` per word, as when each copied word opens a new panel on top of the
  last.
- For each word: `open(with:)`, then wait until `ai` is `.done` or `.failed` (30 s limit). Record
  `metrics.aiExample` (example on screen), `metrics.aiDone` (Add enabled), and whether the call failed. Wait 1 s
  between words.
- One warm-up call first, then discarded, so a cold prompt cache doesn't count against whichever side runs first.
- `KOTONOHA_BENCH_ROUNDS` sets the rounds (default 5). `KOTONOHA_BENCH_LABEL` names the output file.
- Each call appends one JSON line to `/tmp/kotonoha-bench/<label>.jsonl`: word, round, model, `exampleMs`, `doneMs`,
  failed, error, and the AI example sentence (used by `bench_compare.py --words`).

**Comparison.** `scripts/bench_compare.py before.jsonl after.jsonl` prints, for example time and done time on each
side:

- n, mean ± 95% CI (1.96·sd/√n), median, p90, max, share under 3 s, and failures;
- the difference of the means with its 95% CI (Welch: 1.96·√(sd₁²/n₁ + sd₂²/n₂)).

A step counts as faster only if that CI is entirely below zero. The average is the headline number. p90 and max
stay in the report because the thinking tail is what users notice, and an average can hide how often it happens.

**Procedure.**

1. Commit step 0 alone. That commit is the baseline. Check it out next to the working copy:
   `git worktree add ../kotonoha-baseline <step-0 commit>`.
2. Alternate the two sides, A B A B, 5 rounds each time:

   ```
   (cd ../kotonoha-baseline && KOTONOHA_BENCH=1 KOTONOHA_BENCH_LABEL=before scripts/test.sh --filter AILatencyBenchmark)
   KOTONOHA_BENCH=1 KOTONOHA_BENCH_LABEL=after scripts/test.sh --filter AILatencyBenchmark
   ```

   Alternating spreads API load and time-of-day drift over both sides. Two alternations give 100 calls per side.
   That is enough to see step 1 (0.25–1.8 s) and the model's tail. Step 2 (~0.3 s) needs all 100: with a spread of
   ~1 s per call, the difference's error margin is about ±0.3 s.
3. Compare: `python3 -I scripts/bench_compare.py /tmp/kotonoha-bench/before.jsonl /tmp/kotonoha-bench/after.jsonl`.
4. Measure each step against the step before it: baseline vs step 1, step 1 vs step 1+2, Haiku 5.5 vs 4.5. Each
   gain is then attributed to its own change. Record the numbers in this ADR and in mvp-plan.md's measurement table.

Each comparison is about 200 Haiku calls with ~20k cached input tokens each, on the user's Claude plan.

## Tests

Unit tests use Swift Testing with fake `claude` shell scripts, as in `EntrySwitchTests`.

- `ClaudeCodeClientTests` (new):
  - the stream finishes at the `result` line (the fake prints a result, then `sleep 5`; the stream must end in
    < 2 s);
  - `explain` returns at `result`;
  - the Word goes over stdin, not argv (the fake logs `"$@"` and `head -n 1` of stdin);
  - a prepared process is used (one launch logged);
  - with different Known words the prepared process is terminated (logged by a `trap … TERM`) and a fresh one
    launches.
- `ChildProcessTests`: `send` to a child that already exited doesn't crash.
- `EntrySwitchTests`: a sentence corrected later in the same reply is used (1 call); a rejected reply is asked
  once more (2 calls).
- `ClaudePrewarmerTests`: `warm` launches once, a second `warm` does nothing, `stop` terminates, and `take` hands
  over only a live process.

## Verification

1. `swift format -i -r Sources Tests`, `swift build` without warnings, `scripts/test.sh`.
2. `KOTONOHA_LIVE=1 scripts/test.sh --filter Live`: the real CLI with stream-json input.
3. The benchmark comparisons above, one per step.
4. `scripts/e2e.sh on` and `scripts/e2e.sh ja`: `aiDoneMs` close to `aiExampleMs`.
5. By hand:
   - with a panel open, `ps` shows one idle `claude`; with all panels closed, none;
   - leave a panel open for over 10 minutes, then look up a word: the stale process is replaced and the lookup
     works.
6. After merging: `scripts/install.sh`.

## Results (2026-11-16)

`AILatencyBenchmark`, 100 calls per side (10 words × 5 rounds × 2 alternations), means with 95% CI, Welch
difference. "Example" is when the sentence shows; "done" is when Add is enabled.

Session 1 (afternoon, quiet API), step 0 vs step 1 as first written (with the early break):

| | example | done | example under 3 s | failed |
|---|---|---|---|---|
| step 0 | 1.53 ± 0.19 s (median 1.20) | 1.89 ± 0.18 s (median 1.61) | 91% | 3 |
| step 1 | 1.38 ± 0.13 s (median 1.19) | 1.59 ± 0.12 s (median 1.44) | 97% | 7 |
| difference | −0.15 ± 0.23 s (none) | **−0.30 ± 0.22 s** | | |

Session 2 (evening, noisy API: tails up to 17 s, 6 of step 0's calls timed out at 30 s), all four sides rotated
in one session (step 1 here is the fixed one, without the early break):

| | example | done | p90 done | example under 3 s | failed |
|---|---|---|---|---|---|
| step 0 | 2.40 ± 0.33 s (median 1.68) | 3.17 ± 0.39 s (median 2.34) | 5.35 s | 73% | 11 (6 timeouts) |
| step 1 | 2.87 ± 0.54 s (median 1.62) | 3.07 ± 0.54 s (median 1.85) | 5.51 s | 71% | 3 |
| step 2 | 1.78 ± 0.27 s (median 1.36) | 1.97 ± 0.26 s (median 1.58) | 2.97 s | 91% | 2 |
| step 2 + Haiku 4.5 | 1.13 ± 0.05 s (median 1.06) | 1.35 ± 0.05 s (median 1.27) | 1.54 s | 100% | 1 |

- Step 0 → 1: no significant difference in session 2's noise (done −0.10 ± 0.67 s); session 1 measured −0.30 s.
- Step 1 → 2: **example −1.09 ± 0.60 s, done −1.10 ± 0.60 s**, more than the ~0.3 s the CLI's startup alone
  explains. Inference, not measured separately: on this Mac endpoint security (Kandji, SentinelOne) also checks
  every launch, and that cost now falls before the word is known.
- Step 0 → 2 overall: **example −0.62 ± 0.43 s, done −1.20 ± 0.47 s.**
- Haiku 5.5 → 4.5 (both with step 2): **example −0.65 ± 0.27 s, done −0.63 ± 0.27 s**, and no tail (max 2.6 s
  against 11.4 s). Its sentences are plainer and some are wrong: 「この野は桜の花が咲きました」,
  「システムは新しいバージョンへ遷移しました」 (遷移 misused), 「プロジェクトの予定をご確認ですか。了解です。」. Haiku 5.5's
  are more natural and more business-like (「来週の会議で検討したいと思います」, 「保存すると、画面が遷移します」). Both
  get 野 wrong. Raw data: [0009-benchmark/](0009-benchmark/); `scripts/bench_compare.py … --words` prints the
  table of word × model.

Found while implementing:

- `FileHandle.bytes` reads one pipe at a time across the whole app: while one child was quiet, another child's
  output waited (a child that printed at once was read 2 s late, with even one quiet child). `ChildProcess` reads
  stdout through a readability handler now (c91d725). This mattered for overlapping calls (entry switches, Ask AI
  while an example runs), not for the sequential benchmark.
- Endpoint security holds each launch of a new executable file until it has checked it; with many test fakes
  starting at once this took seconds. All fakes share one script file now (the suite runs in ~2 s, was ~4 s).

## Considered and not included

- Sending a second, duplicate request when the first is slow, to cut API spikes: it doubles usage on slow calls.
- Showing the Tatoeba example while the AI runs: it reverses the loading-state decision of the panel cleanup
  (d691d95).
- A smaller Known-word list: only ~0.1 s, and fewer words for the i+1 sentence.
- `CLAUDE_CODE_DISABLE_THINKING=1`: measured, and Haiku 5.5 still thinks.

## Consequences

- With steps 1–2: Add is enabled as soon as the answer is complete, and calls after the first in a panel session
  skip Claude Code's startup (measured above: done 1.2 s sooner on average; done under 3 s 91% instead of 71%, example under 3 s 91%
  instead of 73%).
- While a panel is open, one idle `claude` process (~207 MB) runs. It is gone when the last panel closes.
- All i+1 calls depend on Claude Code's `--input-format stream-json`. A CLI change there would break every call,
  not just the warm ones. The live suite covers it.
- The thinking tail (+2–4 s on about 1 word in 5) stays unless step 4 picks Haiku 4.5.
