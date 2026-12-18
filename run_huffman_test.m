%% RUN_HUFFMAN_TEST - Entropy coding stage for P14: packet stream vs Huffman (.p14h)
% Same images and targets as run_benchmarks (peppers, lighthouse, football x 40/35/30/25 dB).
% For every case the SAME quantized blocks are written three ways:
%   packet  : group's rle_encode stream (int16 tokens + 6-byte header per 8x8 block)
%   tokens  : only the int16 RLE tokens (the packet stream without its headers)
%   huffman : huffman_encode (.p14h): DPCM DC + (run,size) AC + per-image Huffman tables
% Decoding the .p14h must give back exactly the same quantized blocks (lossless stage),
% so the image quality is identical and only the size changes.
% Produces in ./outputs/huffman/:
%   huffman_results.csv, huffman_bpp.png, bins/*.p14h

clear; clc; close all;

script_dir = fileparts(mfilename('fullpath'));
if isempty(script_dir)
    script_dir = pwd;
end
out_dir = fullfile(script_dir, 'outputs', 'huffman');
bin_dir = fullfile(out_dir, 'bins');
if ~exist(bin_dir, 'dir'), mkdir(bin_dir); end

images  = {'peppers.png', 'lighthouse.png', 'football.jpg'};
targets = [40, 35, 30, 25];

rows = {};
fprintf('=====================================================================================================\n');
fprintf(' P14 ENTROPY CODING: packet stream vs Huffman (.p14h)\n');
fprintf('=====================================================================================================\n');
fprintf('%-11s %4s %5s %8s | %9s %9s %9s | %6s %6s %6s | %7s %5s %5s %5s\n', ...
    'image', 'dB', 'Q', 'RGB dB', 'packet B', 'tokens B', 'huff B', 'bpp', 'bpp', 'bpp', 'gain', 'CR', 'enc s', 'dec s');

for ii = 1:numel(images)
    img = images{ii};
    [~, base, ~] = fileparts(img);
    for tt = 1:numel(targets)
        target = targets(tt);
        evalc('[Y, Cb_sub, Cr_sub, orig_r, orig_c, orig_rgb] = init_encoder(img, false);');
        evalc('[Y_dct, Cb_dct, Cr_dct] = apply_2d_dct(Y, Cb_sub, Cr_sub, false);');
        evalc('[Y_q, Cb_q, Cr_q, opt_Q, y_psnr] = quantize_and_optimize(Y, Cb_sub, Cr_sub, Y_dct, Cb_dct, Cr_dct, target, false, ''psnr'');');
        evalc('[tx, pkt] = rle_encode(Y_q, Cb_q, Cr_q, orig_r, orig_c, opt_Q);');

        p14h = fullfile(bin_dir, sprintf('%s_psnr%d.p14h', base, target));
        t0 = tic;
        st = huffman_encode(Y_q, Cb_q, Cr_q, orig_r, orig_c, opt_Q, p14h);
        t_enc = toc(t0);
        t0 = tic;
        [Yd, Cbd, Crd, rr, cc, Qd] = huffman_decode(p14h);
        t_dec = toc(t0);

        exact = isequal(Yd, Y_q) && isequal(Cbd, Cb_q) && isequal(Crd, Cr_q) ...
            && rr == orig_r && cc == orig_c && abs(Qd - opt_Q) < 1e-9;
        if ~exact
            error('run_huffman_test: %s @ %d dB: Huffman decode does not match the encoder input.', base, target);
        end

        evalc('[Yr, Cbr, Crr] = apply_inverse_dct(Yd, Cbd, Crd, Qd);');
        evalc('rgb = reconstruct_image(Yr, Cbr, Crr, rr, cc);');
        ref = orig_rgb(1:size(rgb, 1), 1:size(rgb, 2), :);
        rgb_db = 10 * log10(1 / mean((rgb(:) - ref(:)).^2));

        n_pix = size(Y_q, 1) * size(Y_q, 2);
        packet_b = numel(tx);
        tokens_b = pkt.payload_bytes;
        huff_b   = st.file_bytes;
        bpp = 8 * [packet_b, tokens_b, huff_b] / n_pix;
        gain = packet_b / huff_b;
        cr = pkt.uncompressed_bytes / huff_b;

        fprintf('%-11s %4d %5.2f %8.2f | %9d %9d %9d | %6.3f %6.3f %6.3f | %6.2fx %5.1f %5.2f %5.2f\n', ...
            base, target, opt_Q, rgb_db, packet_b, tokens_b, huff_b, bpp, gain, cr, t_enc, t_dec);

        rows(end + 1, :) = {base, target, opt_Q, y_psnr, rgb_db, packet_b, tokens_b, huff_b, ...
            st.table_bytes, st.y_bits, st.cb_bits, st.cr_bits, bpp(1), bpp(2), bpp(3), ...
            pkt.byte_cr, cr, gain, t_enc, t_dec, exact}; %#ok<SAGROW>
    end
end
fprintf('-----------------------------------------------------------------------------------------------------\n');
fprintf(' bpp columns: packet / tokens / huffman. gain = packet bytes / Huffman bytes. CR = raw RGB / Huffman.\n');
fprintf(' All %d Huffman files decoded back to exactly the same quantized blocks.\n', size(rows, 1));

T = cell2table(rows, 'VariableNames', {'image', 'target_y_db', 'Q', 'y_psnr', 'rgb_psnr', ...
    'packet_bytes', 'token_bytes', 'huffman_bytes', 'table_bytes', 'y_bits', 'cb_bits', 'cr_bits', ...
    'bpp_packet', 'bpp_tokens', 'bpp_huffman', 'cr_packet', 'cr_huffman', 'gain', ...
    'enc_s', 'dec_s', 'exact_decode'});
writetable(T, fullfile(out_dir, 'huffman_results.csv'));

% Figure: bits per pixel of the three formats for every case
f = figure('Visible', 'off', 'Position', [100 100 1100 450]);
labels = strcat(T.image, {' '}, string(T.target_y_db), ' dB');
b = bar(categorical(labels, labels), [T.bpp_packet, T.bpp_tokens, T.bpp_huffman]);
b(1).FaceColor = [0.55 0.55 0.55];
b(2).FaceColor = [0.30 0.55 0.85];
b(3).FaceColor = [0.85 0.45 0.15];
ylabel('bits per pixel');
legend({'packet stream (group)', 'int16 tokens only', 'Huffman (.p14h)'}, 'Location', 'northeast');
title('P14: size of the same quantized image in three formats (lower is better)');
grid on;
exportgraphics(f, fullfile(out_dir, 'huffman_bpp.png'), 'Resolution', 130);
close(f);
fprintf(' Saved: outputs/huffman/huffman_results.csv, outputs/huffman/huffman_bpp.png\n');
