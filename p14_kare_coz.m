function rgb = p14_kare_coz(bitstream)
%P14_KARE_COZ  P14 bitstream'inden RGB kare (hızlı sürüm, uint8).
%
%   rgb = p14_kare_coz(bitstream)
%
%   Grubun alıcı zinciriyle (decode_rle -> inverse_zigzag ->
%   apply_inverse_dct -> reconstruct_image) AYNI matematik; figür açmaz,
%   dosya okumaz, 8x8 blokları tek seferde işler.
%   Çıktı 16'nın katına kırpılmış boyuttadır (reconstruct_image gibi).

satir = bitstream(1);
sutun = bitstream(2);
Q = bitstream(3) / 2;
dizi = ters_rle(bitstream(4:end));

pad_r = floor(satir / 16) * 16;
pad_c = floor(sutun / 16) * 16;
y_len = pad_r * pad_c;
c_len = y_len / 4;

Y  = kanala(dizi(1:y_len),                         pad_r,     pad_c,     'lum',   Q);
Cb = kanala(dizi(y_len + 1:y_len + c_len),         pad_r / 2, pad_c / 2, 'chrom', Q);
Cr = kanala(dizi(y_len + c_len + 1:y_len + 2 * c_len), pad_r / 2, pad_c / 2, 'chrom', Q);

Cb = imresize(Cb, 2, 'bicubic');
Cr = imresize(Cr, 2, 'bicubic');
rgb = im2uint8(ycbcr2rgb(cat(3, Y, Cb(1:pad_r, 1:pad_c), Cr(1:pad_r, 1:pad_c))));
end


function kanal = kanala(seq, h, w, tur, Q)
% Zig-zag dizisi -> 8x8 bloklar -> ters kuantizasyon -> IDCT -> kanal matrisi.
B = zeros(64, numel(seq) / 64);
B(p14_zigzag(), :) = reshape(seq, 64, []);         % ters zig-zag
B = reshape(B, 8, 8, []) .* (p14_q_tablosu(tur) * Q);
D = dctmtx(8);
B = pagemtimes(pagemtimes(D', B), D);               % her bloğa idct2
A = permute(reshape(B, 8, 8, w / 8, h / 8), [1 4 2 3]);   % (i, blok_satir, j, blok_sutun)
kanal = reshape(A, h, w);
end


function dizi = ters_rle(veri)
% decode_rle'deki kuralın aynısı: 0 görünce sonraki sayı sıfır adedi.
veri = double(veri(:)');
dizi = zeros(1, numel(veri) + sum(veri(find(veri(1:end-1) == 0) + 1)));   % üst sınır
k = 1; i = 1; n = numel(veri);
while i <= n
    if veri(i) == 0
        k = k + veri(i + 1);                         % sıfırlar zaten sıfır: sadece ilerle
        i = i + 2;
    else
        dizi(k) = veri(i);
        k = k + 1;
        i = i + 1;
    end
end
dizi = dizi(1:k - 1);
end
