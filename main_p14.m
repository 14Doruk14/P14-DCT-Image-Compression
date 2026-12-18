function [results, final_rgb, orig_rgb] = main_p14(image_path, param_val, bin_filename, show_plots, mode)
% MAIN_P14 End-to-end runner for P14 DCT-Based Image Compression System
%   Usage:
%     main_p14('peppers.png', 35)                                % Target Y-PSNR = 35 dB
%     main_p14('peppers.png', 30, 'out.bin', false, 'rgb')       % Target end-to-end RGB PSNR = 30 dB
%     main_p14('peppers.png', 3.2, 'out.bin', false, 'q')        % Direct Q = 3.2
%     [res, rec_rgb, orig_rgb] = main_p14('lighthouse.png', 30, 'lh.bin', false, 'psnr');

if nargin < 1 || isempty(image_path)
    image_path = 'peppers.png';
end
if nargin < 5 || isempty(mode)
    mode = 'psnr';
end
mode = lower(strtrim(char(mode)));

if nargin < 2 || isempty(param_val)
    if strcmp(mode, 'q')
        param_val = 2.0;
    else
        param_val = 35;
    end
end
if nargin < 3 || isempty(bin_filename)
    [~, base_name, ~] = fileparts(image_path);
    if strcmp(mode, 'q')
        bin_filename = sprintf('%s_q%.2f.bin', base_name, param_val);
    elseif strcmp(mode, 'rgb')
        bin_filename = sprintf('%s_rgb%d.bin', base_name, round(param_val));
    else
        bin_filename = sprintf('%s_psnr%d.bin', base_name, round(param_val));
    end
end
if nargin < 4 || isempty(show_plots)
    show_plots = true;
end

% --- STAGE 1: TRANSMITTER ---
[Y, Cb_sub, Cr_sub, orig_r, orig_c, orig_rgb] = init_encoder(image_path, show_plots);
[Y_dct, Cb_dct, Cr_dct]                       = apply_2d_dct(Y, Cb_sub, Cr_sub, show_plots);
[Y_q, Cb_q, Cr_q, opt_Q, y_psnr]              = quantize_and_optimize(Y, Cb_sub, Cr_sub, Y_dct, Cb_dct, Cr_dct, param_val, show_plots, mode, [], orig_rgb);
[bitstream, pkt_info]                         = rle_encode(Y_q, Cb_q, Cr_q, orig_r, orig_c, opt_Q);

% --- STAGE 2: COMMUNICATION CHANNEL ---
export_payload(bitstream, bin_filename);

% --- STAGE 3: RECEIVER ---
[Y_seq, Cb_seq, Cr_seq, pad_r, pad_c, opt_Q_rx, rx_stats] = decode_rle(bin_filename);
[Y_q_rec, Cb_q_rec, Cr_q_rec]                             = inverse_zigzag(Y_seq, Cb_seq, Cr_seq, pad_r, pad_c);
exact_match = isequal(Y_q, Y_q_rec) && isequal(Cb_q, Cb_q_rec) && isequal(Cr_q, Cr_q_rec);
[Y_rec, Cb_rec, Cr_rec]                                   = apply_inverse_dct(Y_q_rec, Cb_q_rec, Cr_q_rec, opt_Q_rx);
[final_rgb]                                               = reconstruct_image(Y_rec, Cb_rec, Cr_rec, orig_r, orig_c);
[mse_val, psnr_val, ssim_val]                             = analyze_performance(image_path, final_rgb, show_plots);

target_y_val = NaN;
target_rgb_val = NaN;
if strcmp(mode, 'psnr')
    target_y_val = param_val;
elseif strcmp(mode, 'rgb')
    target_rgb_val = param_val;
end

results = struct( ...
    'image', image_path, ...
    'mode', mode, ...
    'processed_size', [pad_r, pad_c], ...
    'target_y_psnr', target_y_val, ...
    'target_rgb_psnr', target_rgb_val, ...
    'optimal_Q', opt_Q, ...
    'achieved_y_psnr', y_psnr, ...
    'total_packets', pkt_info.total_packets, ...
    'y_packets', pkt_info.y_packets, ...
    'cb_packets', pkt_info.cb_packets, ...
    'cr_packets', pkt_info.cr_packets, ...
    'uncompressed_bytes', pkt_info.uncompressed_bytes, ...
    'payload_bytes', pkt_info.payload_bytes, ...
    'header_bytes', pkt_info.header_bytes, ...
    'file_bytes', rx_stats.file_bytes, ...
    'overhead_pct', pkt_info.overhead_pct, ...
    'byte_cr', pkt_info.byte_cr, ...
    'exact_decode_match', exact_match, ...
    'rgb_mse', mse_val, ...
    'rgb_psnr', psnr_val, ...
    'rgb_ssim', ssim_val);
end
