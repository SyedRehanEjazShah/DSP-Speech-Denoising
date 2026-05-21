function segsnr_db = compute_segsnr(clean, test, fs, frame_ms)

    % Default frame duration: 20 ms (standard for speech processing)
    if nargin < 4
        frame_ms = 20;
    end

    % Ensure column vectors
    clean = clean(:);
    test  = test(:);

    % Match lengths (trim to shorter)
    min_len = min(length(clean), length(test));
    clean = clean(1:min_len);
    test  = test(1:min_len);

    % Frame parameters
    frame_len = round((frame_ms / 1000) * fs);  % Samples per frame
    num_frames = floor(min_len / frame_len);     % Total non-overlapping frames

    % Compute per-frame SNR
    frame_snr = zeros(num_frames, 1);

    for i = 1:num_frames
        % Extract frame boundaries
        idx_start = (i - 1) * frame_len + 1;
        idx_end   = i * frame_len;

        % Extract clean and noise frames
        clean_frame = clean(idx_start:idx_end);
        noise_frame = clean_frame - test(idx_start:idx_end);

        % Energy of clean speech frame
        E_speech = sum(clean_frame.^2);
        % Energy of noise (error) frame
        E_noise  = sum(noise_frame.^2);

        % Avoid log of zero: only compute SNR if both energies are nonzero
        if E_speech > 1e-10 && E_noise > 1e-10
            frame_snr(i) = 10 * log10(E_speech / E_noise);
        elseif E_speech > 1e-10
            frame_snr(i) = 35;   % Perfect match, cap at upper limit
        else
            frame_snr(i) = -10;  % Silent frame, cap at lower limit
        end
    end

    % Clip per-frame SNR to [-10, 35] dB range (standard practice)
    frame_snr = max(min(frame_snr, 35), -10);

    % Average across all frames
    segsnr_db = mean(frame_snr);
end
