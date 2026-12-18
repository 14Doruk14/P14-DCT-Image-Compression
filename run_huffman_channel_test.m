%% RUN_HUFFMAN_CHANNEL_TEST - Size vs robustness: group packet stream vs packetized Huffman
% One image (peppers, target Y-PSNR 35 dB, same as run_channel_test), quantized once.
% Formats sent through the SAME channel_sim:
%   group packets : rle_encode (int16 tokens, 1 block per packet, 1-byte checksum)
%   Huffman N=k   : huffman_packetize, k blocks per packet, DC restart + CRC-16 per packet
% Receivers: decode_rle_robust / huffman_decode_robust, lost blocks filled with conceal_blocks
% ('interp', the best method of run_channel_test). Packet loss and bit errors, 20 trials each.
% Produces in ./outputs/huffman_channel/:
%   huffman_channel_results.csv, huffman_channel_sizes.csv, huffman_channel_curves.png,
%   huffman_channel_examples.png

clear; clc; close all;

script_dir = fileparts(mfilename('fullpath'));
if isempty(script_dir)
    script_dir = pwd;
end
out_dir = fullfile(script_dir, 'outputs', 'huffman_channel');
if ~exist(out_dir, 'dir'), mkdir(out_dir); end

image_path = 'peppers.png';
target_db  = 35;
conceal    = 'interp';
N_list     = [1, 4, 16, 64, 256];
loss_list  = [0, 0.005, 0.01, 0.02, 0.05, 0.10, 0.20];
ber_list   = [0, 1e-5, 3e-5, 1e-4, 3e-4, 1e-3];
n_trials   = 20;

%% 1. Transmitter (once) and all formats
evalc('[Y, Cb_sub, Cr_sub, orig_r, orig_c, orig_rgb] = init_encoder(image_path, false);');
evalc('[Y_dct, Cb_dct, Cr_dct] = apply_2d_dct(Y, Cb_sub, Cr_sub, false);');
evalc('[Y_q, Cb_q, Cr_q, opt_Q, y_psnr] = quantize_and_optimize(Y, Cb_sub, Cr_sub, Y_dct, Cb_dct, Cr_dct, target_db, false, ''psnr'');');
evalc('[tx_group, pkt] = rle_encode(Y_q, Cb_q, Cr_q, orig_r, orig_c, opt_Q);');
sent = {Y_q, Cb_q, Cr_q};

fmt = struct('name', {}, 'tx', {}, 'bounds', {}, 'huffman', {});
fmt(1).name = 'group packets';
fmt(1).tx = tx_group;
fmt(1).bounds = [];
fmt(1).huffman = false;
for k = 1:numel(N_list)
    [tx, info] = huffman_packetize(Y_q, Cb_q, Cr_q, orig_r, orig_c, opt_Q, N_list(k));
    fmt(end + 1).name = sprintf('Huffman N=%d', N_list(k)); %#ok<SAGROW>
    fmt(end).tx = tx;
    fmt(end).bounds = info;
    fmt(end).huffman = true;
end
n_fmt = numel(fmt);
p14h = fullfile(tempdir, 'p14_unpacketized.p14h');
st_h = huffman_encode(Y_q, Cb_q, Cr_q, orig_r, orig_c, opt_Q, p14h);
delete(p14h);

[clean_rgb, ~] = receive(fmt(1), fmt(1).tx, conceal, orig_r, orig_c);
clean_psnr = rgb_psnr(clean_rgb, orig_rgb);
n_pix = size(Y_q, 1) * size(Y_q, 2);

fprintf('==========================================================================\n');
fprintf(' P14 SIZE vs ROBUSTNESS: %s, target Y-PSNR %d dB, Q = %.2f, error-free RGB %.2f dB\n', ...
    image_path, target_db, opt_Q, clean_psnr);
fprintf('==========================================================================\n');
fprintf(' %-16s %9s %8s %7s %9s\n', 'format', 'bytes', 'packets', 'bpp', 'vs group');
size_rows = {};
for f = 1:n_fmt
    if fmt(f).huffman
        n_pk = fmt(f).bounds.packets;
    else
        n_pk = pkt.total_packets;
    end
    b = numel(fmt(f).tx);
    fprintf(' %-16s %9d %8d %7.3f %8.2fx\n', fmt(f).name, b, n_pk, 8 * b / n_pix, numel(tx_group) / b);
    size_rows(end + 1, :) = {fmt(f).name, b, n_pk, 8 * b / n_pix}; %#ok<SAGROW>
end
fprintf(' %-16s %9d %8s %7.3f %8.2fx   (no packets: one bit error breaks the rest)\n', ...
    '.p14h (whole)', st_h.file_bytes, '-', 8 * st_h.file_bytes / n_pix, numel(tx_group) / st_h.file_bytes);
size_rows(end + 1, :) = {'.p14h (whole)', st_h.file_bytes, 1, 8 * st_h.file_bytes / n_pix};
writetable(cell2table(size_rows, 'VariableNames', {'Format', 'Bytes', 'Packets', 'Bpp'}), ...
    fullfile(out_dir, 'huffman_channel_sizes.csv'));

%% 2. Trials (same seeds for every format)
rows = {};
exps = {'loss', loss_list; 'ber', ber_list};
res = struct();
for e = 1:2
    exp_name = exps{e, 1};
    x_list = exps{e, 2};
    fprintf('\n %s:\n %-9s', upper(exp_name), exp_name);
    fprintf(' %15s', fmt.name);
    fprintf('\n');
    psnr_mean = zeros(numel(x_list), n_fmt);
    for k = 1:numel(x_list)
        fprintf(' %-9g', x_list(k));
        for f = 1:n_fmt
            p = zeros(n_trials, 1);
            lost_pct = zeros(n_trials, 1);
            false_acc = 0;
            for t = 1:n_trials
                seed = 1000 * e + 100 * k + t;
                if strcmp(exp_name, 'loss')
                    rx = channel_sim(fmt(f).tx, 0, x_list(k), seed, fmt(f).bounds);
                else
                    rx = channel_sim(fmt(f).tx, x_list(k), 0, seed, fmt(f).bounds);
                end
                [rgb, lost, q] = receive(fmt(f), rx, conceal, orig_r, orig_c);
                p(t) = rgb_psnr(rgb, orig_rgb);
                n_lost = nnz(lost.Y) + nnz(lost.Cb) + nnz(lost.Cr);
                lost_pct(t) = 100 * n_lost / (numel(lost.Y) + numel(lost.Cb) + numel(lost.Cr));
                false_acc = false_acc + count_false_accepts(q, sent, lost);
            end
            psnr_mean(k, f) = mean(p);
            rows(end + 1, :) = {exp_name, x_list(k), fmt(f).name, numel(fmt(f).tx), ...
                mean(p), std(p), mean(lost_pct), false_acc}; %#ok<SAGROW>
            fprintf(' %8.2f (%4.1f%%)', mean(p), mean(lost_pct));
        end
        fprintf('\n');
    end
    res.(exp_name) = psnr_mean;
end
fprintf('\n cells: mean RGB PSNR in dB (lost blocks %%), %s concealment, %d trials\n', conceal, n_trials);

T = cell2table(rows, 'VariableNames', {'Experiment', 'Value', 'Format', 'Bytes', ...
    'Mean_RGB_PSNR_dB', 'Std_dB', 'Lost_Blocks_Pct', 'False_Accepts'});
writetable(T, fullfile(out_dir, 'huffman_channel_results.csv'));
fprintf(' False accepts (damaged block accepted as good): group %d, Huffman %d\n', ...
    sum(T.False_Accepts(strcmp(T.Format, 'group packets'))), ...
    sum(T.False_Accepts(~strcmp(T.Format, 'group packets'))));

%% 3. Figure: size + two robustness curves
names = {fmt.name};
colors = [0 0 0; lines(n_fmt - 1)];
styles = [{'--s'}, repmat({'-o'}, 1, n_fmt - 1)];   % group dashed: it lies on top of N=1
widths = [2.2, 1.4 * ones(1, n_fmt - 1)];
f1 = figure('Visible', 'off', 'Position', [100 100 1500 440]);
subplot(1, 3, 1);
bb = bar(categorical(names, names), cellfun(@numel, {fmt.tx}) / 1024, 'FaceColor', 'flat');
bb.CData = colors;
ylabel('stream size (KB)');
title(sprintf('Size (whole .p14h: %.1f KB)', st_h.file_bytes / 1024));
grid on;

subplot(1, 3, 2); hold on; grid on;
for f = 1:n_fmt
    plot(100 * loss_list, res.loss(:, f), styles{f}, 'Color', colors(f, :), 'LineWidth', widths(f));
end
yline(clean_psnr, '--k', 'Error-free');
xlabel('Packet loss (%)'); ylabel('RGB PSNR (dB)');
title('Packet erasures (interp concealment)');
legend(names, 'Location', 'southwest');

subplot(1, 3, 3); hold on; grid on;
nz = ber_list > 0;
for f = 1:n_fmt
    plot(ber_list(nz), res.ber(nz, f), styles{f}, 'Color', colors(f, :), 'LineWidth', widths(f));
end
set(gca, 'XScale', 'log');
yline(clean_psnr, '--k', 'Error-free');
xlabel('Bit error rate'); ylabel('RGB PSNR (dB)');
title('Bit errors (bad packet -> its blocks lost)');
legend(names, 'Location', 'southwest');
exportgraphics(f1, fullfile(out_dir, 'huffman_channel_curves.png'), 'Resolution', 120);
close(f1);

%% 4. Example images at 10% packet loss: for every format the trial closest to its mean PSNR
%    (a single random trial can be very lucky or unlucky when a stream has only a few packets)
show = [1, find(N_list == 16) + 1, find(N_list == 256) + 1];
ex_loss = 0.10;
f2 = figure('Visible', 'off', 'Position', [100 100 1500 420]);
for s = 1:numel(show)
    f = show(s);
    ps = zeros(1, n_trials);
    for t = 1:n_trials
        rx = channel_sim(fmt(f).tx, 0, ex_loss, 500 + t, fmt(f).bounds);
        ps(t) = rgb_psnr(receive(fmt(f), rx, conceal, orig_r, orig_c), orig_rgb);
    end
    [~, t] = min(abs(ps - mean(ps)));
    rx = channel_sim(fmt(f).tx, 0, ex_loss, 500 + t, fmt(f).bounds);
    [rgb, lost] = receive(fmt(f), rx, conceal, orig_r, orig_c);
    subplot(1, numel(show), s);
    imshow(rgb);
    title(sprintf('%s: %.1f KB, %d blocks lost, %.2f dB', fmt(f).name, numel(fmt(f).tx) / 1024, ...
        nnz(lost.Y) + nnz(lost.Cb) + nnz(lost.Cr), ps(t)));
end
sgtitle(sprintf('%d%% packet loss, interp concealment (typical trial of %d)', round(100 * ex_loss), n_trials));
exportgraphics(f2, fullfile(out_dir, 'huffman_channel_examples.png'), 'Resolution', 110);
close(f2);
fprintf(' Saved: outputs/huffman_channel/\n');

%% Local functions
function [rgb, lost, q] = receive(fm, rx, method, orig_r, orig_c)
% Robust decode -> dequantize + IDCT -> conceal lost blocks -> RGB.  q = received quantized channels.
if fm.huffman
    [Yq, Cbq, Crq, ~, ~, Q, lost] = huffman_decode_robust(rx);
else
    [Ys, Cbs, Crs, pr, pc, Q, lost] = decode_rle_robust(rx);
    evalc('[Yq, Cbq, Crq] = inverse_zigzag(Ys, Cbs, Crs, pr, pc);');
end
q = {Yq, Cbq, Crq};
evalc('[Yr, Cbr, Crr] = apply_inverse_dct(Yq, Cbq, Crq, Q);');
Yc  = conceal_blocks(Yr,  lost.Y,  method);
Cbc = conceal_blocks(Cbr, lost.Cb, method);
Crc = conceal_blocks(Crr, lost.Cr, method);
evalc('rgb = reconstruct_image(Yc, Cbc, Crc, orig_r, orig_c);');
end

function p = rgb_psnr(a, ref)
ref = ref(1:size(a, 1), 1:size(a, 2), :);
p = 10 * log10(1 / mean((double(a(:)) - double(ref(:))).^2));
end

function n = count_false_accepts(q, sent, lost)
% Blocks marked as received but different from what was sent
lost_c = {lost.Y, lost.Cb, lost.Cr};
n = 0;
for c = 1:3
    [h, w] = size(sent{c});
    a = reshape(permute(reshape(q{c}, 8, h / 8, 8, w / 8), [1 3 4 2]), 64, []);
    b = reshape(permute(reshape(sent{c}, 8, h / 8, 8, w / 8), [1 3 4 2]), 64, []);
    n = n + nnz(~lost_c{c}(:)' & any(a ~= b, 1));
end
end
