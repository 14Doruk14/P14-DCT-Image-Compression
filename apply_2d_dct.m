function [Y_dct, Cb_dct, Cr_dct] = apply_2d_dct(Y, Cb_sub, Cr_sub, show_plot)
% APPLY_2D_DCT Applies manual 8x8 2D-DCT (my_dct2, no built-in dct2) to Y, Cb, Cr
if nargin < 4
    show_plot = true;
end

Y_dct  = block_dct(Y);
Cb_dct = block_dct(Cb_sub);
Cr_dct = block_dct(Cr_sub);

if show_plot
    figure('Name', 'Stage 1: 8x8 2D-DCT Transformation (Manual)', 'NumberTitle', 'off');

    subplot(1,2,1);
    imshow(Y(1:64, 1:64));
    title('Spatial Domain (Pixels)');

    subplot(1,2,2);
    imshow(log(abs(Y_dct(1:64, 1:64)) + 1), []);
    title('Frequency Domain (Manual 2D-DCT)');
    colormap(gca, jet);
    colorbar;
end
end

function out = block_dct(channel)
[h, w] = size(channel);
out = zeros(h, w);
for r = 1:8:h
    for c = 1:8:w
        out(r:r+7, c:c+7) = my_dct2(channel(r:r+7, c:c+7));
    end
end
end
