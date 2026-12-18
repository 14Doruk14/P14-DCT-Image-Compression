%% RUN_CHANNEL_TEST - Noisy channel + error concealment experiment for the P14 packet stream
% Stage 2 (communication channel) made realistic:
%   1. Encode one image once (target Y-PSNR) -> compact 8x8 block packet stream.
%   2. Send it through channel_sim with packet loss OR bit errors (several random trials).
%   3. Receive with decode_rle_robust (re-synchronises, keeps every intact block).
%   4. Fill the lost blocks with conceal_blocks: none / dc / interp, measure RGB PSNR.
% Produces in ./outputs/channel/:
%   channel_results.csv, channel_psnr_curves.png, channel_examples.png
%
% The original decode_rle stops at the first bad packet; this is shown once at the start.

clear; clc; close all;

script_dir = fileparts(mfilename('fullpath'));
if isempty(script_dir)
    script_dir = pwd;
end
out_dir = fullfile(script_dir, 'outputs', 'channel');
if ~exist(out_dir, 'dir'), mkdir(out_dir); end

image_path = 'peppers.png';
target_db  = 35;
n_trials   = 5;
methods    = {'none', 'dc', 'interp'};
loss_list  = [0, 0.005, 0.01, 0.02, 0.05, 0.10, 0.20];   % packet loss probability
ber_list   = [0, 1e-5, 3e-5, 1e-4, 3e-4, 1e-3];           % bit error rate

%% 1. Transmitter (once)
evalc('[Y, Cb_sub, Cr_sub, orig_r, orig_c, orig_rgb] = init_encoder(image_path, false);');
evalc('[Y_dct, Cb_dct, Cr_dct] = apply_2d_dct(Y, Cb_sub, Cr_sub, false);');
evalc('[Y_q, Cb_q, Cr_q, opt_Q, y_psnr] = quantize_and_optimize(Y, Cb_sub, Cr_sub, Y_dct, Cb_dct, Cr_dct, target_db, false, ''psnr'');');
evalc('[tx, pkt_info] = rle_encode(Y_q, Cb_q, Cr_q, orig_r, orig_c, opt_Q);');

[clean_rgb, ~, clean_st, clean_seq] = receive(tx, {'none'}, orig_r, orig_c);
clean_psnr = rgb_psnr(clean_rgb{1}, orig_rgb);

fprintf('==============================================================\n');
fprintf(' P14 NOISY CHANNEL TEST: %s, target Y-PSNR %d dB, Q = %.2f\n', image_path, target_db, opt_Q);
fprintf(' Stream: %d bytes, %d packets (%d blocks). Error-free RGB PSNR: %.2f dB\n', ...
    numel(tx), pkt_info.total_packets, clean_st.total_blocks, clean_psnr);

% The original receiver on a damaged stream
[rx_demo, demo_st] = channel_sim(tx, 0, 0.01, 1);
tmp_bin = fullfile(tempdir, 'p14_channel_demo.bin');
export_payload_quiet(rx_demo, tmp_bin);
try
    evalc('decode_rle(tmp_bin);');
    fprintf(' Original decode_rle with 1%% packet loss: decoded (unexpected)\n');
catch err
    fprintf(' Original decode_rle with 1%% packet loss (%d packets dropped):\n   -> %s\n', ...
        demo_st.dropped_packets, err.message);
end
delete(tmp_bin);
fprintf('==============================================================\n');

%% 2. Trials
rows = {};
exps = {'loss', loss_list; 'ber', ber_list};
res = struct();
for e = 1:2
    exp_name = exps{e, 1};
    x_list = exps{e, 2};
    psnr_mean = zeros(numel(x_list), numel(methods));
    for k = 1:numel(x_list)
        p = zeros(n_trials, numel(methods));
        lost_pct = zeros(n_trials, 1);
        false_acc = zeros(n_trials, 1);
        for t = 1:n_trials
            if strcmp(exp_name, 'loss')
                [rx, ~] = channel_sim(tx, 0, x_list(k), 1000 * e + 100 * k + t);
            else
                [rx, ~] = channel_sim(tx, x_list(k), 0, 1000 * e + 100 * k + t);
            end
            [rgbs, lost, st, seq] = receive(rx, methods, orig_r, orig_c);
            for m = 1:numel(methods)
                p(t, m) = rgb_psnr(rgbs{m}, orig_rgb);
            end
            lost_pct(t) = 100 * st.lost_blocks / st.total_blocks;
            false_acc(t) = count_false_accepts(seq, clean_seq, lost);
        end
        psnr_mean(k, :) = mean(p, 1);
        for m = 1:numel(methods)
            rows(end + 1, :) = {exp_name, x_list(k), methods{m}, mean(p(:, m)), std(p(:, m)), ...
                mean(lost_pct), sum(false_acc)}; %#ok<SAGROW>
        end
        fprintf(' %-4s = %-7g | lost blocks %5.2f%% | PSNR none %5.2f  dc %5.2f  interp %5.2f dB | false accepts %d\n', ...
            exp_name, x_list(k), mean(lost_pct), psnr_mean(k, 1), psnr_mean(k, 2), psnr_mean(k, 3), sum(false_acc));
    end
    res.(exp_name) = psnr_mean;
end

T = cell2table(rows, 'VariableNames', ...
    {'Experiment', 'Value', 'Method', 'Mean_RGB_PSNR_dB', 'Std_dB', 'Lost_Blocks_Pct', 'False_Accepts'});
writetable(T, fullfile(out_dir, 'channel_results.csv'));

%% 3. Curves
labels = {'No concealment', 'DC (neighbour mean)', 'Edge interpolation'};
styles = {'-o', '-s', '-^'};
f1 = figure('Name', 'P14 channel: PSNR vs channel errors', 'Position', [100 100 1100 420]);
subplot(1, 2, 1); hold on; grid on;
for m = 1:numel(methods)
    plot(100 * loss_list, res.loss(:, m), styles{m}, 'LineWidth', 1.5);
end
yline(clean_psnr, '--k', 'Error-free');
xlabel('Packet loss (%)'); ylabel('RGB PSNR (dB)');
title('Packet erasures'); legend(labels, 'Location', 'southwest');

subplot(1, 2, 2); hold on; grid on;
nz = ber_list > 0;
for m = 1:numel(methods)
    semilogx(ber_list(nz), res.ber(nz, m), styles{m}, 'LineWidth', 1.5);
end
set(gca, 'XScale', 'log');
yline(clean_psnr, '--k', 'Error-free');
xlabel('Bit error rate'); ylabel('RGB PSNR (dB)');
title('Bit errors (checksum -> block dropped)'); legend(labels, 'Location', 'southwest');
exportgraphics(f1, fullfile(out_dir, 'channel_psnr_curves.png'));

%% 4. Example images at 5% packet loss
[rx, ex_st] = channel_sim(tx, 0, 0.05, 7);
[rgbs, ~, st] = receive(rx, methods, orig_r, orig_c);
f2 = figure('Name', 'P14 channel: 5% packet loss', 'Position', [100 100 1000 760]);
subplot(2, 2, 1); imshow(clean_rgb{1});
title(sprintf('Error-free channel (%.2f dB)', clean_psnr));
for m = 1:numel(methods)
    subplot(2, 2, m + 1); imshow(rgbs{m});
    title(sprintf('%s (%.2f dB)', labels{m}, rgb_psnr(rgbs{m}, orig_rgb)));
end
sgtitle(sprintf('5%% packet loss: %d packets dropped, %d of %d blocks lost', ...
    ex_st.dropped_packets, st.lost_blocks, st.total_blocks));
exportgraphics(f2, fullfile(out_dir, 'channel_examples.png'));

fprintf('Saved: %s\n', out_dir);

%% Local functions
function [rgbs, lost, st, seq] = receive(rx, methods, orig_r, orig_c)
% Robust decode once, then reconstruct with every concealment method
[Ys, Cbs, Crs, pr, pc, Q, lost, st] = decode_rle_robust(rx);
seq = {Ys, Cbs, Crs};
evalc('[Yq, Cbq, Crq] = inverse_zigzag(Ys, Cbs, Crs, pr, pc);');
evalc('[Yr, Cbr, Crr] = apply_inverse_dct(Yq, Cbq, Crq, Q);');
rgbs = cell(1, numel(methods));
for m = 1:numel(methods)
    Yc  = conceal_blocks(Yr,  lost.Y,  methods{m});
    Cbc = conceal_blocks(Cbr, lost.Cb, methods{m});
    Crc = conceal_blocks(Crr, lost.Cr, methods{m});
    evalc('rgbs{m} = reconstruct_image(Yc, Cbc, Crc, orig_r, orig_c);');
end
end

function p = rgb_psnr(a, ref)
mse_val = mean((double(a(:)) - double(ref(:))).^2);
p = 10 * log10(1 / mse_val);
end

function n = count_false_accepts(seq, clean_seq, lost)
% Blocks that were accepted but differ from what was sent (corruption the checksum missed)
lost_c = {lost.Y, lost.Cb, lost.Cr};
n = 0;
for c = 1:3
    a = reshape(seq{c}, 64, []);
    b = reshape(clean_seq{c}, 64, []);
    n = n + nnz(~lost_c{c} & any(a ~= b, 1));
end
end

function export_payload_quiet(bytes, fname)
fid = fopen(fname, 'w');
fwrite(fid, uint8(bytes), 'uint8');
fclose(fid);
end
