function [Y, Cb_sub, Cr_sub, satir, sutun] = p14_renk_ayir(rgb)
%P14_RENK_AYIR  init_encoder'ın figürsüz, dosyasız hali: RGB -> Y, Cb, Cr (4:2:0).
%   Görüntü 16'nın katına KIRPILIR (init_encoder gibi). satir/sutun orijinal boyut.
rgb = im2double(rgb);
[satir, sutun, ~] = size(rgb);
pad_r = floor(satir / 16) * 16;
pad_c = floor(sutun / 16) * 16;
ycc = rgb2ycbcr(rgb(1:pad_r, 1:pad_c, :));
Y = ycc(:, :, 1);
Cb_sub = ycc(1:2:end, 1:2:end, 2);
Cr_sub = ycc(1:2:end, 1:2:end, 3);
end
