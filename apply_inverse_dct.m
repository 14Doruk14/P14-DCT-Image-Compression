function [Y_rec, Cb_rec, Cr_rec] = apply_inverse_dct(Y_q_rec, Cb_q_rec, Cr_q_rec, optimal_Q)
% APPLY_INVERSE_DCT Dequantizes 8x8 blocks and applies manual 2D-IDCT (my_idct2, no built-in idct2)

% Standard JPEG Quantization Matrices (normalized to [0, 1])
Q_lum = [16 11 10 16 24 40 51 61;
         12 12 14 19 26 58 60 55;
         14 13 16 24 40 57 69 56;
         14 17 22 29 51 87 80 62;
         18 22 37 56 68 109 103 77;
         24 35 55 64 81 104 113 92;
         49 64 78 87 103 121 120 101;
         72 92 95 98 112 100 103 99] / 255;

Q_chrom = [17 18 24 47 99 99 99 99;
           18 21 26 66 99 99 99 99;
           24 26 56 99 99 99 99 99;
           47 66 99 99 99 99 99 99;
           99 99 99 99 99 99 99 99;
           99 99 99 99 99 99 99 99;
           99 99 99 99 99 99 99 99;
           99 99 99 99 99 99 99 99] / 255;

% 1. Inverse Quantization (Dequantization)
fprintf('Applying Inverse Quantization with factor Q=%.2f...\n', optimal_Q);
[hY, wY] = size(Y_q_rec);
[hC, wC] = size(Cb_q_rec);
Y_dct_rec  = Y_q_rec  .* (repmat(Q_lum,   hY / 8, wY / 8) * optimal_Q);
Cb_dct_rec = Cb_q_rec .* (repmat(Q_chrom, hC / 8, wC / 8) * optimal_Q);
Cr_dct_rec = Cr_q_rec .* (repmat(Q_chrom, hC / 8, wC / 8) * optimal_Q);

% 2. Manual Inverse 2D-DCT (my_idct2)
fprintf('Converting from frequency domain back to spatial domain using manual 2D-IDCT...\n');
Y_rec  = block_idct(Y_dct_rec);
Cb_rec = block_idct(Cb_dct_rec);
Cr_rec = block_idct(Cr_dct_rec);

fprintf('Inverse Quantization and Manual IDCT completed successfully.\n');
end

function out = block_idct(channel_dct)
[h, w] = size(channel_dct);
out = zeros(h, w);
for r = 1:8:h
    for c = 1:8:w
        out(r:r+7, c:c+7) = my_idct2(channel_dct(r:r+7, c:c+7));
    end
end
end
