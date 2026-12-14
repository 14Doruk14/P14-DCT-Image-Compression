function bitstream = p14_kare_kodla(rgb, Q)
%P14_KARE_KODLA  Bir RGB kareyi P14 bitstream'ine çevirir (hızlı sürüm).
%
%   bitstream = p14_kare_kodla(rgb, Q)
%
%   Grubun zinciriyle (init_encoder -> apply_2d_dct -> quantize ->
%   rle_encode) AYNI matematik ve AYNI çıktı biçimi:
%     [satir, sutun, Q*2, RLE verisi ...]
%   Farkı: figür açmaz, blockproc ve büyüyen diziler yerine 8x8 blokları
%   tek seferde işler. Video gibi çok kareli işlerde kullanılır.
%   Bire bir aynı sonuç verdiği p14_video_dogrula ile test edilir.
%
%   rgb : uint8 (ya da 0-1 double) RGB görüntü
%   Q   : kuantizasyon ölçeği (0.5'in katı)

[Y, Cb, Cr, satir, sutun] = p14_renk_ayir(rgb);

Yq  = p14_bloklara(Y,  'lum',    Q);
Cbq = p14_bloklara(Cb, 'chrom',  Q);
Crq = p14_bloklara(Cr, 'chrom',  Q);

dizi = [Yq, Cbq, Crq];
bitstream = [satir, sutun, Q * 2, rle(dizi)];
end


function Zseq = p14_bloklara(kanal, tur, Q)
% Kanal -> 8x8 bloklar -> DCT -> kuantizasyon -> zig-zag -> tek satır dizi.
% Blok sırası rle_encode ile aynı: satır satır (dış döngü satır, iç döngü sütun).
[h, w] = size(kanal);
A = reshape(kanal, 8, h / 8, 8, w / 8);            % A(i, blok_satir, j, blok_sutun)
B = reshape(permute(A, [1 3 4 2]), 8, 8, []);       % 8x8xN, sütun bloğu hızlı değişir
D = dctmtx(8);
B = pagemtimes(pagemtimes(D, B), D');                % her bloğa dct2
B = round(B ./ (p14_q_tablosu(tur) * Q));            % kuantizasyon
B = reshape(B, 64, []);
Z = B(p14_zigzag(), :);                              % her blok zig-zag sırasıyla
Zseq = Z(:)';
end


function out = rle(dizi)
% rle_encode'daki kuralın aynısı: sıfır serisi -> [0, adet], diğerleri olduğu gibi.
nz = find(dizi ~= 0);
onceki = [0, nz(1:end-1)];
seri = nz - onceki - 1;                              % her sıfır olmayanın önündeki sıfır sayısı
son = numel(dizi) - max([nz 0]);                     % sondaki sıfırlar
out = zeros(1, numel(nz) + 2 * nnz(seri) + 2 * (son > 0));
k = 1;
for m = 1:numel(nz)
    if seri(m) > 0
        out(k) = 0; out(k + 1) = seri(m); k = k + 2;
    end
    out(k) = dizi(nz(m)); k = k + 1;
end
if son > 0
    out(k) = 0; out(k + 1) = son;
end
end
