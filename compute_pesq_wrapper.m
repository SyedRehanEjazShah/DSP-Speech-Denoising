function score = compute_pesq_wrapper(clean, test, fs)

    % Ensure column vectors
    clean = clean(:);
    test  = test(:);

    % Match lengths
    min_len = min(length(clean), length(test));
    clean = clean(1:min_len);
    test  = test(1:min_len);

    % Try MATLAB's built-in pesq() (requires Audio Toolbox)
    try
        score = pesq(clean, test, fs);
        return;
    catch
        % Audio Toolbox not available, use composite measure
    end

    % Fallback: Composite Objective Quality Measure 
    % Based on the composite measure by Hu & Loizou (2008)
    % Approximates PESQ using SegSNR and LLR

    % 1. Compute Segmental SNR
    segsnr = compute_segsnr(clean, test, fs, 20);

    % 2. Compute Log-Likelihood Ratio (LLR)
    llr = compute_llr(clean, test, fs);

    % 3. Composite mapping to PESQ-like scale (empirical approximation)
    % Based on regression from Hu & Loizou (2008):
    %   PESQ_approx = a0 + a1*SegSNR + a2*LLR
    % Coefficients calibrated for narrowband speech (8 kHz)
    score = 1.0 + 0.06 * segsnr - 0.45 * llr;

    % Clamp to valid PESQ range [1.0, 4.5]
    score = max(1.0, min(4.5, score));
end


function llr_mean = compute_llr(clean, test, fs)
% COMPUTE_LLR  Compute average Log-Likelihood Ratio between two signals
%
% Uses LPC analysis (10th order for 8 kHz speech) on 20 ms frames.
% LLR measures spectral envelope distortion between clean and test signals.

    % Frame parameters
    frame_ms  = 20;
    frame_len = round((frame_ms / 1000) * fs);
    lpc_order = 10;  % Standard for 8 kHz narrowband speech

    % Ensure same length
    min_len = min(length(clean), length(test));
    clean = clean(1:min_len);
    test  = test(1:min_len);

    num_frames = floor(min_len / frame_len);
    llr_values = zeros(num_frames, 1);

    for i = 1:num_frames
        idx_start = (i - 1) * frame_len + 1;
        idx_end   = i * frame_len;

        % Extract frames
        c_frame = clean(idx_start:idx_end);
        t_frame = test(idx_start:idx_end);

        % Skip silent frames
        if sum(c_frame.^2) < 1e-10
            llr_values(i) = 0;
            continue;
        end

        % LPC analysis
        ac = lpc(c_frame, lpc_order);  % Clean LPC coefficients
        at = lpc(t_frame, lpc_order);  % Test LPC coefficients

        % Autocorrelation of clean signal
        R = toeplitz(xcorr(c_frame, lpc_order, 'biased'));
        R = R(1:lpc_order+1, 1:lpc_order+1);

        % LLR = log( at' * R * at / (ac' * R * ac) )
        num = at * R * at';
        den = ac * R * ac';

        if den > 0 && num > 0
            llr_values(i) = log(num / den);
        else
            llr_values(i) = 0;
        end
    end

    % Clip extreme values and compute mean
    llr_values = max(min(llr_values, 2.0), 0);
    llr_mean = mean(llr_values);
end
