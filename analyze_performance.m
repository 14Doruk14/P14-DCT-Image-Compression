function [mse_val, psnr_val, ssim_val, ssim_map] = analyze_performance(original_image_path, final_rgb, show_plot)
% ANALYZE_PERFORMANCE Computes end-to-end 8-bit RGB MSE, PSNR, and SSIM (plus local SSIM map)
if nargin < 3
    show_plot = true;
end

% 1. Re-read the Original Image, ensure 3-channel RGB, and match reconstructed dimensions
[img_orj, cmap] = imread(original_image_path);
if ~isempty(cmap)
    img_orj = ind2rgb(img_orj, cmap);
elseif size(img_orj, 3) == 1
    img_orj = repmat(img_orj, 1, 1, 3);
elseif size(img_orj, 3) > 3
    img_orj = img_orj(:, :, 1:3);
end

[h, w, ~] = size(final_rgb);
img_orj = img_orj(1:h, 1:w, :);

% 2. Convert both images to standard 8-bit (0-255) format
img_orj_8   = im2uint8(img_orj);
final_rgb_8 = im2uint8(final_rgb);

% 3. Compute MSE (Mean Squared Error) in double precision
diff = double(img_orj_8) - double(final_rgb_8);
mse_val = mean(diff(:).^2);

% 4. Compute PSNR (Peak Signal-to-Noise Ratio)
if mse_val == 0
    psnr_val = inf;
else
    psnr_val = 10 * log10((255^2) / mse_val);
end

% 5. Compute SSIM (Structural Similarity Index Measure) and Local SSIM Map
[ssim_val, ssim_map] = ssim(final_rgb_8, img_orj_8);

% 6. Print the Final System Performance Report to the Command Window
fprintf('\n======================================================\n');
fprintf('       FINAL SYSTEM PERFORMANCE ANALYSIS (STAGE 3)    \n');
fprintf('======================================================\n');
fprintf('Final End-to-End MSE  (Error)      : %.2f\n', mse_val);
fprintf('Final End-to-End PSNR (Quality)    : %.2f dB\n', psnr_val);
fprintf('Final End-to-End SSIM (Perceptual) : %.4f\n', ssim_val);
fprintf('======================================================\n');

if show_plot
    figure('Name', 'Stage 3: Final Performance Analysis (PSNR & SSIM)', 'NumberTitle', 'off');

    subplot(1,3,1);
    imshow(img_orj_8);
    title('Original Uncompressed');

    subplot(1,3,2);
    imshow(final_rgb_8);
    title(sprintf('Reconstructed RGB\n(PSNR: %.2f dB | SSIM: %.4f)', psnr_val, ssim_val));

    subplot(1,3,3);
    % Display mean local SSIM across RGB channels to highlight structural error locations
    imshow(mean(ssim_map, 3), [0.5 1]);
    colormap(gca, turbo);
    colorbar;
    title(sprintf('Local SSIM Map\n(Mean SSIM: %.4f)', ssim_val));
end
end
