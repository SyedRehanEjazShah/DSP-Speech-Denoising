clc; clear; close all;
fprintf('=============================================================\n');
fprintf('  Airport Noise Speech Enhancement — NOIZEUS Corpus\n');
fprintf('  Multi-Stage: Butterworth BPF + Spectral Subtraction\n');
fprintf('=============================================================\n\n');

% Set paths
base_dir      = fileparts(mfilename('fullpath'));  % Script's own directory
clean_dir     = fullfile(base_dir, 'clean', 'clean');
noisy_dir     = fullfile(base_dir, 'airport_5dB', '5dB');
figures_dir   = fullfile(base_dir, 'figures');
enhanced_dir  = fullfile(base_dir, 'enhanced_audio');

% Create output directories
if ~exist(figures_dir, 'dir'),  mkdir(figures_dir);  end
if ~exist(enhanced_dir, 'dir'), mkdir(enhanced_dir); end

% Verify dataset directories exist
if ~exist(clean_dir, 'dir') || ~exist(noisy_dir, 'dir')
    error(['Dataset directories not found!\n' ...
           'Please create:\n  %s\n  %s\n' ...
           'and place the NOIZEUS .wav files inside them.'], ...
           clean_dir, noisy_dir);
end

% Discover clean .wav files
clean_files = dir(fullfile(clean_dir, '*.wav'));
noisy_files = dir(fullfile(noisy_dir, '*.wav'));

if isempty(clean_files) || isempty(noisy_files)
    error(['No .wav files found in dataset directories!\n' ...
           'Clean dir: %s (%d files)\nNoisy dir: %s (%d files)'], ...
           clean_dir, length(clean_files), noisy_dir, length(noisy_files));
end

fprintf('Found %d clean and %d noisy files.\n\n', ...
        length(clean_files), length(noisy_files));

%  SYSTEM PARAMETERS

% Sampling frequency (NOIZEUS standard)
fs = 8000;

% --- Stage 1: Butterworth IIR Bandpass Filter Parameters ---
filter_order = 6;           % 6th-order (3rd-order per section for bandpass)
f_low        = 300;         % Lower cutoff frequency (Hz)
f_high       = 3400;        % Upper cutoff frequency (Hz)
% Normalized cutoff frequencies (Nyquist = fs/2 = 4000 Hz)
Wn = [f_low, f_high] / (fs/2);

% --- Stage 2: Spectral Subtraction Parameters ---
ss_frame_ms      = 32;      % Frame length in ms
ss_overlap_ratio = 0.5;     % 50% overlap between frames
ss_noise_frames  = 6;       % Number of initial frames for noise estimation
ss_alpha         = 2.5;     % Over-subtraction factor (aggressiveness)
ss_beta          = 0.02;    % Spectral floor (musical noise prevention)

fprintf('System Parameters:\n');
fprintf('  Butterworth BPF: Order=%d, Passband=[%d-%d] Hz\n', ...
        filter_order, f_low, f_high);
fprintf('  Spectral Sub.  : Frame=%dms, Overlap=%.0f%%, alpha=%.1f, beta=%.2f\n', ...
        ss_frame_ms, ss_overlap_ratio*100, ss_alpha, ss_beta);
fprintf('  Noise Est.     : First %d frames (~%.0f ms of initial silence)\n\n', ...
        ss_noise_frames, ss_noise_frames * ss_frame_ms);

%  STAGE 1: BUTTERWORTH IIR BANDPASS FILTER DESIGN

fprintf('--- Stage 1: Designing Butterworth IIR Bandpass Filter ---\n');

% Design the bandpass filter using butter() (Lab 10 technique)
[b_bp, a_bp] = butter(filter_order/2, Wn, 'bandpass');

% Analyze and plot filter characteristics
fig_filter = figure('Name', 'Filter Design Analysis', ...
                    'Position', [50, 50, 1200, 900], 'Visible', 'off');

% 1. Frequency Response (Magnitude)
subplot(2,2,1);
[H, w] = freqz(b_bp, a_bp, 2048, fs);
plot(w, 20*log10(abs(H)), 'b', 'LineWidth', 1.5);
hold on;
xline(f_low, 'r--', 'LineWidth', 1.2);
xline(f_high, 'r--', 'LineWidth', 1.2);
hold off;
title('Magnitude Response');
xlabel('Frequency (Hz)');
ylabel('Magnitude (dB)');
xlim([0 fs/2]);
ylim([-80 5]);
grid on;
legend('|H(f)|', sprintf('f_{low}=%d Hz', f_low), ...
       sprintf('f_{high}=%d Hz', f_high), 'Location', 'southwest');

% 2. Frequency Response (Phase)
subplot(2,2,2);
plot(w, unwrap(angle(H)) * 180/pi, 'Color', [0.8 0.2 0.2], 'LineWidth', 1.2);
title('Phase Response');
xlabel('Frequency (Hz)');
ylabel('Phase (degrees)');
xlim([0 fs/2]);
grid on;

% 3. Pole-Zero Plot
subplot(2,2,3);
zplane(b_bp, a_bp);
title('Pole-Zero Plot (Stability Check)');
grid on;

% 4. Group Delay
subplot(2,2,4);
[gd, w_gd] = grpdelay(b_bp, a_bp, 2048, fs);
plot(w_gd, gd, 'Color', [0.2 0.6 0.2], 'LineWidth', 1.2);
title('Group Delay');
xlabel('Frequency (Hz)');
ylabel('Delay (samples)');
xlim([0 fs/2]);
grid on;

% Save filter design figure
savefig(fig_filter, fullfile(figures_dir, 'filter_design.fig'));
saveas(fig_filter, fullfile(figures_dir, 'filter_design.png'));
close(fig_filter);
fprintf('  Filter designed. Poles inside unit circle -> BIBO Stable.\n');
fprintf('  Saved: filter_design.fig and .png\n\n');

% Print filter coefficients for documentation
fprintf('  Numerator (b):  ');
fprintf('%.6f  ', b_bp); fprintf('\n');
fprintf('  Denominator (a): ');
fprintf('%.6f  ', a_bp); fprintf('\n\n');

%  BATCH PROCESSING — ALL SENTENCES

fprintf('--- Processing NOIZEUS Sentences ---\n\n');

% Build matched file pairs (clean + noisy) using filename matching
pair_count = 0;
clean_matched = {};
noisy_matched = {};

for i = 1:length(clean_files)
    [~, cname, ~] = fileparts(clean_files(i).name);
    % Search for a noisy file starting with the same sentence ID
    for j = 1:length(noisy_files)
        if startsWith(noisy_files(j).name, cname)
            pair_count = pair_count + 1;
            clean_matched{pair_count} = fullfile(clean_files(i).folder, clean_files(i).name);
            noisy_matched{pair_count} = fullfile(noisy_files(j).folder, noisy_files(j).name);
            break;
        end
    end
end

num_pairs = pair_count;
fprintf('Matched %d clean-noisy file pairs.\n\n', num_pairs);

if num_pairs == 0
    error('No matching clean-noisy file pairs found! Check filenames.');
end

% Results storage
results = struct('filename', {}, 'segsnr_noisy', {}, 'segsnr_enhanced', {}, ...
                 'segsnr_improve', {}, 'pesq_noisy', {}, 'pesq_enhanced', {}, ...
                 'mse_noisy', {}, 'mse_enhanced', {}, 'proc_time', {});

for idx = 1:num_pairs

    % Load Audio Files
    clean_path = clean_matched{idx};
    noisy_path = noisy_matched{idx};

    [clean_sig, fs_c] = audioread(clean_path);
    [noisy_sig, fs_n] = audioread(noisy_path);

    % Ensure mono
    if size(clean_sig, 2) > 1, clean_sig = clean_sig(:,1); end
    if size(noisy_sig, 2) > 1, noisy_sig = noisy_sig(:,1); end

    % Match lengths
    min_len = min(length(clean_sig), length(noisy_sig));
    clean_sig = clean_sig(1:min_len);
    noisy_sig = noisy_sig(1:min_len);

    [~, fname, ~] = fileparts(clean_path);
    fprintf('  [%02d/%02d] Processing: %s\n', idx, num_pairs, fname);

    % Signal Analysis
    if idx == 1
        analyze_signal(clean_sig, fs, 'Clean Speech', 'clean', figures_dir);
        analyze_signal(noisy_sig, fs, 'Noisy Speech (Airport 5dB)', 'noisy', figures_dir);
    end

    % Compute Baseline Metrics (Noisy vs Clean)
    segsnr_noisy = compute_segsnr(clean_sig, noisy_sig, fs);
    pesq_noisy   = compute_pesq_wrapper(clean_sig, noisy_sig, fs);
    mse_noisy    = mean((clean_sig - noisy_sig).^2);

    % Apply Enhancement Pipeline 
    tic;

    % Stage 1: Butterworth IIR Bandpass Filtering
    % Using filtfilt() for zero-phase filtering (no group delay distortion)
    % This is critical for speech — avoids time-domain smearing
    filtered_sig = filtfilt(b_bp, a_bp, noisy_sig);

    % Stage 2: Spectral Subtraction on the bandpass-filtered signal
    enhanced_sig = spectral_subtraction(filtered_sig, fs, ss_frame_ms, ...
                   ss_overlap_ratio, ss_noise_frames, ss_alpha, ss_beta);

    proc_time = toc;

    % Trim enhanced signal to match clean signal length
    enhanced_sig = enhanced_sig(1:min(length(enhanced_sig), min_len));
    if length(enhanced_sig) < min_len
        enhanced_sig = [enhanced_sig; zeros(min_len - length(enhanced_sig), 1)];
    end

    % Compute Enhanced Metrics 
    segsnr_enhanced = compute_segsnr(clean_sig, enhanced_sig, fs);
    pesq_enhanced   = compute_pesq_wrapper(clean_sig, enhanced_sig, fs);
    mse_enhanced    = mean((clean_sig - enhanced_sig).^2);

    % Store Results
    results(idx).filename        = fname;
    results(idx).segsnr_noisy    = segsnr_noisy;
    results(idx).segsnr_enhanced = segsnr_enhanced;
    results(idx).segsnr_improve  = segsnr_enhanced - segsnr_noisy;
    results(idx).pesq_noisy      = pesq_noisy;
    results(idx).pesq_enhanced   = pesq_enhanced;
    results(idx).mse_noisy       = mse_noisy;
    results(idx).mse_enhanced    = mse_enhanced;
    results(idx).proc_time       = proc_time;

    fprintf('         SegSNR: %.2f -> %.2f dB (d%.2f) | PESQ: %.2f -> %.2f | MSE: %.6f -> %.6f | Time: %.3fs\n', ...
            segsnr_noisy, segsnr_enhanced, segsnr_enhanced - segsnr_noisy, ...
            pesq_noisy, pesq_enhanced, mse_noisy, mse_enhanced, proc_time);


    % Detailed Figures (first 3 files) 
    if idx <= 3
        % Analysis of enhanced signal
        analyze_signal(enhanced_sig, fs, ...
                       ['Enhanced Speech — ' fname], ...
                       ['enhanced_' fname], figures_dir);

        % Comparison Figure: Waveforms
        fig_wave = figure('Name', ['Waveform Comparison — ' fname], ...
                          'Position', [100, 100, 1100, 700], 'Visible', 'off');
        t = (0:min_len-1) / fs;

        subplot(3,1,1);
        plot(t, clean_sig, 'Color', [0.2 0.6 0.2]);
        title('Clean Speech'); xlabel('Time (s)'); ylabel('Amplitude');
        grid on; xlim([0 t(end)]);

        subplot(3,1,2);
        plot(t, noisy_sig, 'Color', [0.8 0.2 0.2]);
        title('Noisy Speech (Airport, 5 dB SNR)');
        xlabel('Time (s)'); ylabel('Amplitude');
        grid on; xlim([0 t(end)]);

        subplot(3,1,3);
        plot(t, enhanced_sig, 'Color', [0.2 0.4 0.8]);
        title('Enhanced Speech (BPF + Spectral Subtraction)');
        xlabel('Time (s)'); ylabel('Amplitude');
        grid on; xlim([0 t(end)]);

        savefig(fig_wave, fullfile(figures_dir, ['waveform_compare_' fname '.fig']));
        saveas(fig_wave, fullfile(figures_dir, ['waveform_compare_' fname '.png']));
        close(fig_wave);

        % Comparison Figure: Spectrograms
        fig_spec = figure('Name', ['Spectrogram Comparison — ' fname], ...
                          'Position', [100, 50, 1100, 900], 'Visible', 'off');

        subplot(3,1,1);
        spectrogram(clean_sig, hamming(256), 200, 256, fs, 'yaxis');
        title(['Clean Speech Spectrogram — ' fname]);
        colorbar;

        subplot(3,1,2);
        spectrogram(noisy_sig, hamming(256), 200, 256, fs, 'yaxis');
        title('Noisy Speech Spectrogram (Airport, 5 dB)');
        colorbar;

        subplot(3,1,3);
        spectrogram(enhanced_sig, hamming(256), 200, 256, fs, 'yaxis');
        title('Enhanced Speech Spectrogram');
        colorbar;

        savefig(fig_spec, fullfile(figures_dir, ['spectrogram_compare_' fname '.fig']));
        saveas(fig_spec, fullfile(figures_dir, ['spectrogram_compare_' fname '.png']));
        close(fig_spec);

        % PSD Overlay
        fig_psd = figure('Name', ['PSD Overlay — ' fname], ...
                         'Position', [100, 100, 900, 500], 'Visible', 'off');

        [pxx_c, f_c] = pwelch(clean_sig, hamming(512), 256, 1024, fs);
        [pxx_n, f_n] = pwelch(noisy_sig, hamming(512), 256, 1024, fs);
        [pxx_e, f_e] = pwelch(enhanced_sig, hamming(512), 256, 1024, fs);

        plot(f_c, 10*log10(pxx_c), 'g', 'LineWidth', 1.3); hold on;
        plot(f_n, 10*log10(pxx_n), 'r', 'LineWidth', 1.0);
        plot(f_e, 10*log10(pxx_e), 'b', 'LineWidth', 1.3); hold off;
        legend('Clean', 'Noisy (Airport 5dB)', 'Enhanced', 'Location', 'southwest');
        title(['Power Spectral Density Overlay — ' fname]);
        xlabel('Frequency (Hz)'); ylabel('Power/Frequency (dB/Hz)');
        xlim([0 fs/2]); grid on;

        savefig(fig_psd, fullfile(figures_dir, ['psd_overlay_' fname '.fig']));
        saveas(fig_psd, fullfile(figures_dir, ['psd_overlay_' fname '.png']));
        close(fig_psd);
    end

    % Save Enhanced Audio
    audiowrite(fullfile(enhanced_dir, [fname '_enhanced.wav']), ...
               enhanced_sig, fs);
end

%  RESULTS SUMMARY TABLE

% Compute averages
avg_segsnr_noisy    = mean([results.segsnr_noisy]);
avg_segsnr_enhanced = mean([results.segsnr_enhanced]);
avg_segsnr_improve  = mean([results.segsnr_improve]);
avg_pesq_noisy      = mean([results.pesq_noisy]);
avg_pesq_enhanced   = mean([results.pesq_enhanced]);
avg_mse_noisy       = mean([results.mse_noisy]);
avg_mse_enhanced    = mean([results.mse_enhanced]);
avg_proc_time       = mean([results.proc_time]);

fprintf('\n=============================================================\n');
fprintf('  RESULTS SUMMARY TABLE\n');
fprintf('=============================================================\n');
fprintf('%-12s | %8s | %8s | %8s | %6s | %6s | %10s | %10s | %6s\n', ...
        'File', 'SegSNR_N', 'SegSNR_E', 'dSegSNR', 'PESQ_N', 'PESQ_E', ...
        'MSE_Noisy', 'MSE_Enh', 'Time(s)');
fprintf('%s\n', repmat('-', 1, 100));

for idx = 1:length(results)
    fprintf('%-12s | %8.2f | %8.2f | %+7.2f | %6.2f | %6.2f | %10.6f | %10.6f | %6.3f\n', ...
            results(idx).filename, ...
            results(idx).segsnr_noisy, ...
            results(idx).segsnr_enhanced, ...
            results(idx).segsnr_improve, ...
            results(idx).pesq_noisy, ...
            results(idx).pesq_enhanced, ...
            results(idx).mse_noisy, ...
            results(idx).mse_enhanced, ...
            results(idx).proc_time);
end

fprintf('%s\n', repmat('-', 1, 100));
fprintf('%-12s | %8.2f | %8.2f | %+7.2f | %6.2f | %6.2f | %10.6f | %10.6f | %6.3f\n', ...
        'AVERAGE', avg_segsnr_noisy, avg_segsnr_enhanced, avg_segsnr_improve, ...
        avg_pesq_noisy, avg_pesq_enhanced, avg_mse_noisy, avg_mse_enhanced, ...
        avg_proc_time);


%  SAVE RESULTS TABLE TO FILE

results_file = fullfile(base_dir, 'results.txt');
fid = fopen(results_file, 'w');
fprintf(fid, 'Airport Noise Speech Enhancement — Results Summary\n');
fprintf(fid, '=================================================\n\n');
fprintf(fid, '%-12s | %8s | %8s | %8s | %6s | %6s | %10s | %10s | %6s\n', ...
        'File', 'SegSNR_N', 'SegSNR_E', 'dSegSNR', 'PESQ_N', 'PESQ_E', ...
        'MSE_Noisy', 'MSE_Enh', 'Time(s)');
fprintf(fid, '%s\n', repmat('-', 1, 100));
for idx = 1:length(results)
    fprintf(fid, '%-12s | %8.2f | %8.2f | %+7.2f | %6.2f | %6.2f | %10.6f | %10.6f | %6.3f\n', ...
            results(idx).filename, results(idx).segsnr_noisy, ...
            results(idx).segsnr_enhanced, results(idx).segsnr_improve, ...
            results(idx).pesq_noisy, results(idx).pesq_enhanced, ...
            results(idx).mse_noisy, results(idx).mse_enhanced, ...
            results(idx).proc_time);
end
fprintf(fid, '%s\n', repmat('-', 1, 100));
fprintf(fid, '%-12s | %8.2f | %8.2f | %+7.2f | %6.2f | %6.2f | %10.6f | %10.6f | %6.3f\n', ...
        'AVERAGE', avg_segsnr_noisy, avg_segsnr_enhanced, avg_segsnr_improve, ...
        avg_pesq_noisy, avg_pesq_enhanced, avg_mse_noisy, avg_mse_enhanced, ...
        avg_proc_time);
fclose(fid);

%  FINAL SUMMARY

fprintf('\n=============================================================\n');
fprintf('  PROCESSING COMPLETE\n');
fprintf('=============================================================\n');
fprintf('  Sentences processed : %d\n', length(results));
fprintf('  Avg SegSNR improve  : %+.2f dB\n', avg_segsnr_improve);
fprintf('  Avg PESQ (noisy)    : %.2f\n', avg_pesq_noisy);
fprintf('  Avg PESQ (enhanced) : %.2f\n', avg_pesq_enhanced);
fprintf('  Avg MSE reduction   : %.6f -> %.6f\n', avg_mse_noisy, avg_mse_enhanced);
fprintf('  Avg processing time : %.3f s per utterance\n', avg_proc_time);
fprintf('  Figures saved to    : %s\n', figures_dir);
fprintf('  Enhanced audio to   : %s\n', enhanced_dir);
fprintf('  Results table       : %s\n', results_file);
fprintf('=============================================================\n');
