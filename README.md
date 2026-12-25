# Speech enhancement for airport noise

This MATLAB project compares noisy speech with a clean reference from the NOIZEUS corpus. It uses 8 kHz recordings from the airport noise condition at 5 dB input SNR. The [project report](DSP_Project_Report.pdf) describes the experiment.

> **Reproduction status** — The main script calls `spectral_subtraction`. Its definition is absent from the MATLAB files in the repository root. Full processing requires the original helper on the MATLAB path. The archived outputs have not been independently reproduced here.

## Signal processing pipeline

1. [airport_filter.m](airport_filter.m) pairs clean WAV files with noisy files whose names begin with the clean recording’s stem. Check for ambiguous prefixes before comparing clips.
2. A Butterworth bandpass retains the 300–3,400 Hz speech band. Forward and reverse filtering with `filtfilt` avoids phase delay and requires access to the recorded signal.
3. The script passes the filtered waveform to spectral subtraction and compares the result with the clean reference.
4. [analyze_signal.m](analyze_signal.m) supports visual inspection. The batch script writes figures, enhanced WAV files and a results summary.

## Check the environment

Use MATLAB with Signal Processing Toolbox. Place authorized clean WAVs in `clean/clean/` and corresponding airport recordings in `airport_5dB/5dB/` under the project root. Use these checks from that directory before running the batch.

```matlab
which butter -all
which filtfilt -all
which spectral_subtraction -all
dir('clean/clean/*.wav')
dir('airport_5dB/5dB/*.wav')
```

Once the original helper resolves and both folders contain matching files, run `airport_filter`. Use a working copy because the script writes `results.txt`, `figures/` and `enhanced_audio/`.

## Interpreting the scores

[Segmental SNR](compute_segsnr.m) compares speech and error energy over short frames. The [quality wrapper](compute_pesq_wrapper.m) first attempts a PESQ call. If that call fails, it estimates quality using segmental SNR and log-likelihood ratio. Label fallback scores as estimates and record which branch ran before comparing experiments.
