function [Y_q_rec, Cb_q_rec, Cr_q_rec] = inverse_zigzag(Y_seq, Cb_seq, Cr_seq, pad_r, pad_c)
% 1. Standard 8x8 Zig-Zag Indices
zigzag_order = [1 2 9 17 10 3 4 11 18 25 33 26 19 12 5 6 13 20 27 34 41 49 42 35 28 21 14 7 8 15 22 29 36 43 50 57 58 51 44 37 30 23 16 24 31 38 45 52 59 60 53 46 39 32 40 47 54 61 62 55 48 56 63 64];

% Inverse Mapping: Determine where each element in the 1D array goes in the 8x8 block
inverse_zigzag_order = zeros(1, 64);
inverse_zigzag_order(zigzag_order) = 1:64;

% 2. Helper Function: Fold the 1D sequence back into a matrix of 8x8 blocks
    function rec_channel = rebuild_channel(seq, rows, cols)
        rec_channel = zeros(rows, cols);
        seq_idx = 1;
        for r = 1:8:rows
            for c = 1:8:cols
                % Extract a 64-element segment (1 block) from the sequence
                zz_block = seq(seq_idx : seq_idx + 63);

                % Apply Inverse Zig-Zag to restore the original 8x8 order
                block_1d = zz_block(inverse_zigzag_order);

                % Convert the 1D vector into an 8x8 matrix
                block_2d = reshape(block_1d, [8, 8]);

                % Place the recovered block into its position in the main matrix
                rec_channel(r:r+7, c:c+7) = block_2d;

                % Move to the next block
                seq_idx = seq_idx + 64;
            end
        end
    end

fprintf('Applying Inverse Zig-Zag scan and reconstructing matrices...\n');

% 3. Reconstruct Y, Cb, and Cr channels
% Note: Due to 4:2:0 subsampling, Cb and Cr channels are half size horizontally and vertically
Y_q_rec = rebuild_channel(Y_seq, pad_r, pad_c);
Cb_q_rec = rebuild_channel(Cb_seq, pad_r/2, pad_c/2);
Cr_q_rec = rebuild_channel(Cr_seq, pad_r/2, pad_c/2);

fprintf('Matrices successfully reconstructed as 8x8 blocks.\n');
end