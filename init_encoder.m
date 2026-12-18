function [Y, Cb_sub, Cr_sub, original_rows, original_cols, img_rgb_proc] = init_encoder(image_path, show_plot)
% INIT_ENCODER Stage 1 preprocessing: RGB -> double -> multiple-of-16 crop -> YCbCr -> 4:2:0 subsampling
if nargin < 2
    show_plot = true;
end

% 1. Read the Uncompressed Image and ensure 3-channel RGB
[img_raw, cmap] = imread(image_path);
if ~isempty(cmap)
    img_raw = ind2rgb(img_raw, cmap);
elseif size(img_raw, 3) == 1
    img_raw = repmat(img_raw, 1, 1, 3);
elseif size(img_raw, 3) > 3
    img_raw = img_raw(:, :, 1:3);
end

img_rgb = im2double(img_raw);
[original_rows, original_cols, ~] = size(img_rgb);

% Adjust dimensions to exact multiples of 16 (compatible with 4:2:0 + 8x8 blocks)
pad_r = floor(original_rows / 16) * 16;
pad_c = floor(original_cols / 16) * 16;
if pad_r < 16 || pad_c < 16
    error('init_encoder: Image must be at least 16x16 pixels.');
end
img_rgb_proc = img_rgb(1:pad_r, 1:pad_c, :);

% 2. YCbCr Conversion
img_ycbcr = rgb2ycbcr(img_rgb_proc);
Y  = img_ycbcr(:,:,1);
Cb = img_ycbcr(:,:,2);
Cr = img_ycbcr(:,:,3);

% 3. 4:2:0 Chroma Subsampling
Cb_sub = Cb(1:2:end, 1:2:end);
Cr_sub = Cr(1:2:end, 1:2:end);

% --- OBSERVATION AND TEST BLOCK ---
fprintf('Original RGB Dimensions: %dx%dx3 (Processed: %dx%dx3)\n', original_rows, original_cols, pad_r, pad_c);
fprintf('Y (Luminance) Channel Dimensions: %dx%d\n', size(Y,1), size(Y,2));
fprintf('Subsampled Cb/Cr Dimensions: %dx%d (50%% Total Sample Savings)\n', size(Cb_sub,1), size(Cb_sub,2));

if show_plot
    figure('Name', 'Stage 1: YCbCr Separation and Subsampling', 'NumberTitle', 'off');

    subplot(2,2,1);
    imshow(img_rgb_proc);
    title('Original RGB');

    subplot(2,2,2);
    imshow(Y);
    title('Y Channel (Luminance - Full Resolution)');

    subplot(2,2,3);
    imshow(Cb_sub);
    title('Cb Channel (Blue Difference - Subsampled)');

    subplot(2,2,4);
    imshow(Cr_sub);
    title('Cr Channel (Red Difference - Subsampled)');
end
end
