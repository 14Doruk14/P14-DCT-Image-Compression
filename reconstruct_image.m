function [final_rgb] = reconstruct_image(Y_rec, Cb_rec, Cr_rec, original_rows, original_cols)
% RECONSTRUCT_IMAGE Upsamples Cb/Cr via bicubic interpolation and converts YCbCr -> RGB
fprintf('Combining YCbCr channels and reconstructing RGB image...\n');

% 1. Upsample Cb and Cr channels back to full Y resolution (2x bicubic)
Cb_full = imresize(Cb_rec, 2, 'bicubic');
Cr_full = imresize(Cr_rec, 2, 'bicubic');

% Ensure exact dimensional alignment with Y_rec
[h, w] = size(Y_rec);
Cb_full = Cb_full(1:h, 1:w);
Cr_full = Cr_full(1:h, 1:w);

% 2. Combine Y, Cb, and Cr channels into a single 3D matrix
img_ycbcr_rec = cat(3, Y_rec, Cb_full, Cr_full);

% 3. Convert back from YCbCr to standard RGB color space and clamp to [0, 1]
final_rgb_padded = ycbcr2rgb(img_ycbcr_rec);
final_rgb_padded = min(max(final_rgb_padded, 0), 1);

% 4. Safely crop to available reconstructed dimensions (prevents out-of-bounds if input was cropped)
out_r = min(original_rows, h);
out_c = min(original_cols, w);
final_rgb = final_rgb_padded(1:out_r, 1:out_c, :);

fprintf('Image successfully reconstructed in RGB format (%dx%dx3).\n', out_r, out_c);
end
