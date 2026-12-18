function [Y_q, Cb_q, Cr_q, optimal_Q, achieved_y_psnr] = quantize_and_optimize(Y, Cb_sub, Cr_sub, Y_dct, Cb_dct, Cr_dct, param_val, show_plot, mode, start_Q, orig_rgb)
% QUANTIZE_AND_OPTIMIZE Quantizes DCT blocks using either:
%   mode = 'psnr' (default) -> Closed-loop search: LARGEST Q whose Y-channel PSNR >= target (dB)
%   mode = 'rgb'            -> Closed-loop search: LARGEST Q whose end-to-end RGB PSNR >= target
%                              (needs orig_rgb = cropped original, 6th output of init_encoder;
%                               same 8-bit PSNR as analyze_performance)
%   mode = 'q'              -> Direct quantization using user-specified Q factor
%   start_Q (optional)      -> kept for compatibility, no longer needed (binary search)
%
% Search (18.12): binary search on Q in [0.05, 100] with 0.01 steps (the Meta packet stores
% round(Q*100)), about 14 PSNR evaluations. The returned Q always meets the target; the old
% 0.1-step sweep returned the first Q BELOW the target (all 12 benchmark cases were 0.01-2.6 dB
% short) and was too coarse at small Q.
%
% Uses manual 2D-IDCT (my_idct2) exclusively.

if nargin < 8 || isempty(show_plot)
    show_plot = true;
end
if nargin < 9 || isempty(mode)
    mode = 'psnr';
end
if nargin < 11
    orig_rgb = [];
end
mode = lower(strtrim(char(mode)));

% Standard JPEG Luminance Quantization Matrix (normalized to [0, 1])
Q_lum = [16 11 10 16 24 40 51 61;
         12 12 14 19 26 58 60 55;
         14 13 16 24 40 57 69 56;
         14 17 22 29 51 87 80 62;
         18 22 37 56 68 109 103 77;
         24 35 55 64 81 104 113 92;
         49 64 78 87 103 121 120 101;
         72 92 95 98 112 100 103 99] / 255;

% Standard JPEG Chrominance Quantization Matrix (normalized to [0, 1])
Q_chrom = [17 18 24 47 99 99 99 99;
           18 21 26 66 99 99 99 99;
           24 26 56 99 99 99 99 99;
           47 66 99 99 99 99 99 99;
           99 99 99 99 99 99 99 99;
           99 99 99 99 99 99 99 99;
           99 99 99 99 99 99 99 99;
           99 99 99 99 99 99 99 99] / 255;

% Tile quantization matrices once for fast element-wise block operations
[hY, wY] = size(Y_dct);
[hC, wC] = size(Cb_dct);
Q_lum_full   = repmat(Q_lum,   hY / 8, wY / 8);
Q_chrom_full = repmat(Q_chrom, hC / 8, wC / 8);

switch mode
    case 'q'
        % Direct user-specified Q factor (0.01 precision for lossless Meta packet storage)
        if ~isnumeric(param_val) || ~isscalar(param_val) || ~isfinite(param_val) || param_val <= 0
            error('quantize_and_optimize: Direct Q must be a positive finite scalar.');
        end
        optimal_Q = min(max(round(param_val * 100) / 100, 0.05), 100);
        fprintf('Direct Q Mode: Quantizing with Q = %.2f (manual IDCT)...\n', optimal_Q);

        Y_q = round(Y_dct ./ (Q_lum_full * optimal_Q));
        Y_rec_dct = Y_q .* (Q_lum_full * optimal_Q);
        Y_rec = block_idct_manual(Y_rec_dct);
        mse_val = mean((Y(:) - Y_rec(:)).^2);
        if mse_val == 0
            current_psnr = inf;
        else
            current_psnr = 10 * log10(1^2 / mse_val);
        end

    case {'psnr', 'rgb'}
        % Closed-loop optimization: binary search for the largest Q that still meets the target
        target_psnr = param_val;
        if strcmp(mode, 'rgb')
            if isempty(orig_rgb)
                error('quantize_and_optimize: mode ''rgb'' needs orig_rgb (6th output of init_encoder).');
            end
            fprintf('Target RGB-PSNR Mode: %.2f dB\nBinary search for the largest Q (manual IDCT)...\n', target_psnr);
            ref8 = double(im2uint8(orig_rgb(1:size(Y, 1), 1:size(Y, 2), :)));
            measure = @(q) rgb_psnr_at(q, Y_dct, Cb_dct, Cr_dct, Q_lum_full, Q_chrom_full, ref8);
        else
            fprintf('Target Y-PSNR Mode: %.2f dB\nBinary search for the largest Q (manual IDCT)...\n', target_psnr);
            measure = @(q) y_psnr_at(q, Y, Y_dct, Q_lum_full);
        end

        lo = 5;                      % Q * 100
        hi = 10000;
        p_lo = measure(lo / 100);
        n_eval = 1;
        if p_lo < target_psnr
            fprintf('Warning: target %.2f dB not reachable, smallest Q = %.2f gives %.2f dB.\n', ...
                target_psnr, lo / 100, p_lo);
            hi = lo;
        else
            p_hi = measure(hi / 100);
            n_eval = 2;
            if p_hi >= target_psnr
                lo = hi;             % even the largest Q meets the target
                p_lo = p_hi;
            end
        end
        while hi - lo > 1            % invariant: lo meets the target, hi does not
            mid = floor((lo + hi) / 2);
            p_mid = measure(mid / 100);
            n_eval = n_eval + 1;
            if p_mid >= target_psnr
                lo = mid;
                p_lo = p_mid;
            else
                hi = mid;
            end
        end
        optimal_Q = lo / 100;
        Y_q = round(Y_dct ./ (Q_lum_full * optimal_Q));
        if strcmp(mode, 'rgb')
            current_psnr = y_psnr_at(optimal_Q, Y, Y_dct, Q_lum_full);
            fprintf('Achieved RGB PSNR        : %.2f dB (%d evaluations)\n', p_lo, n_eval);
        else
            current_psnr = p_lo;
            fprintf('PSNR evaluations        : %d\n', n_eval);
        end

    otherwise
        error('quantize_and_optimize: Unknown mode "%s". Use ''psnr'', ''rgb'' or ''q''.', mode);
end

% Quantize Cb and Cr channels using finalized Q
Cb_q = round(Cb_dct ./ (Q_chrom_full * optimal_Q));
Cr_q = round(Cr_dct ./ (Q_chrom_full * optimal_Q));
achieved_y_psnr = current_psnr;

fprintf('--- Quantization Completed ---\n');
fprintf('Selected Q Factor       : %.2f\n', optimal_Q);
fprintf('Achieved Y-Channel PSNR : %.2f dB\n', achieved_y_psnr);

if show_plot
    figure('Name', 'Stage 1: Quantization Effect', 'NumberTitle', 'off');

    subplot(1,2,1);
    imshow(log(abs(Y_dct(1:8, 1:8)) + 1), []);
    title('Before Quantization (DCT Coefficients)');
    colormap(gca, jet); colorbar;

    subplot(1,2,2);
    imshow(log(abs(Y_q(1:8, 1:8)) + 1), []);
    title(sprintf('After Quantization (Q=%.2f)', optimal_Q));
    colormap(gca, jet); colorbar;
end
end

function out = block_idct_manual(channel_dct)
[h, w] = size(channel_dct);
out = zeros(h, w);
for r = 1:8:h
    for c = 1:8:w
        out(r:r+7, c:c+7) = my_idct2(channel_dct(r:r+7, c:c+7));
    end
end
end

function p = y_psnr_at(q, Y, Y_dct, Q_lum_full)
% Y-channel PSNR (0..1 data, peak 1) after quantizing with factor q
Y_rec = block_idct_manual(round(Y_dct ./ (Q_lum_full * q)) .* (Q_lum_full * q));
mse_val = mean((Y(:) - Y_rec(:)).^2);
if mse_val == 0
    p = inf;
else
    p = 10 * log10(1 / mse_val);
end
end

function p = rgb_psnr_at(q, Y_dct, Cb_dct, Cr_dct, Q_lum_full, Q_chrom_full, ref8)
% End-to-end 8-bit RGB PSNR after quantizing all channels with factor q:
% same receiver steps as apply_inverse_dct + reconstruct_image + analyze_performance
Y_rec  = block_idct_manual(round(Y_dct  ./ (Q_lum_full   * q)) .* (Q_lum_full   * q));
Cb_rec = block_idct_manual(round(Cb_dct ./ (Q_chrom_full * q)) .* (Q_chrom_full * q));
Cr_rec = block_idct_manual(round(Cr_dct ./ (Q_chrom_full * q)) .* (Q_chrom_full * q));
[h, w] = size(Y_rec);
Cb_full = imresize(Cb_rec, 2, 'bicubic');
Cr_full = imresize(Cr_rec, 2, 'bicubic');
rgb = ycbcr2rgb(cat(3, Y_rec, Cb_full(1:h, 1:w), Cr_full(1:h, 1:w)));
rgb = min(max(rgb, 0), 1);
d = double(im2uint8(rgb)) - ref8;
mse_val = mean(d(:).^2);
if mse_val == 0
    p = inf;
else
    p = 10 * log10(255^2 / mse_val);
end
end
