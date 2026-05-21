function analyze_signal(sig, fs, sig_title, fig_prefix, save_dir)

    % Ensure column vector
    sig = sig(:);

    % Create save directory if it doesn't exist
    if ~exist(save_dir, 'dir')
        mkdir(save_dir);
    end

    % Time vector
    N = length(sig);
    t = (0:N-1) / fs;

    % Figure: Combined Analysis
    fig = figure('Name', [sig_title ' Analysis'], ...
                 'Position', [100, 100, 1000, 800], 'Visible', 'off');

    % 1. Time-Domain Waveform
    subplot(3,1,1);
    plot(t, sig, 'Color', [0.2 0.4 0.8]);
    title([sig_title ' — Time Domain Waveform']);
    xlabel('Time (s)');
    ylabel('Amplitude');
    grid on;
    xlim([0, t(end)]);

    % 2. Power Spectral Density (Welch's method)
    subplot(3,1,2);
    % Using pwelch: Hamming window of 512 samples, 50% overlap, 1024-point FFT
    [pxx, f_psd] = pwelch(sig, hamming(512), 256, 1024, fs);
    plot(f_psd, 10*log10(pxx), 'Color', [0.8 0.2 0.2], 'LineWidth', 1.2);
    title([sig_title ' — Power Spectral Density (Welch Method)']);
    xlabel('Frequency (Hz)');
    ylabel('Power/Frequency (dB/Hz)');
    grid on;
    xlim([0, fs/2]);

    % 3. Spectrogram
    subplot(3,1,3);
    % Spectrogram: 256-sample Hamming window, 200 overlap, 256-point FFT
    spectrogram(sig, hamming(256), 200, 256, fs, 'yaxis');
    title([sig_title ' — Spectrogram']);
    colorbar;

    % Save figures
    savefig(fig, fullfile(save_dir, [fig_prefix '_analysis.fig']));
    saveas(fig, fullfile(save_dir, [fig_prefix '_analysis.png']));
    close(fig);
end
