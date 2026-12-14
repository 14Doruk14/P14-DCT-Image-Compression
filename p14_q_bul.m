function [Q, psnr_y] = p14_q_bul(rgb, hedef_psnr)
%P14_Q_BUL  quantize_and_optimize'ın arama kuralının hızlı sürümü.
%
%   [Q, psnr_y] = p14_q_bul(rgb, hedef_psnr)
%
%   Kural grupla aynı: Q = 1'den başla, Y kanalının PSNR'si hedefin üstünde
%   kaldıkça Q'yu 0.5 artır (en fazla 50). Döndürülen Q, PSNR'nin hedefe
%   ilk kez indiği (ya da altına düştüğü) değerdir.
[Y, ~, ~] = p14_renk_ayir(rgb);
[h, w] = size(Y);
A = reshape(Y, 8, h / 8, 8, w / 8);
B = reshape(permute(A, [1 3 4 2]), 8, 8, []);
D = dctmtx(8);
B = pagemtimes(pagemtimes(D, B), D');
T = p14_q_tablosu('lum');
Q = 1;
psnr_y = inf;
while psnr_y > hedef_psnr && Q < 50
    Bq = round(B ./ (T * Q)) .* (T * Q);
    R = pagemtimes(pagemtimes(D', Bq), D);
    fark = R - reshape(permute(A, [1 3 4 2]), 8, 8, []);
    mse = mean(fark(:) .^ 2);
    psnr_y = 10 * log10(1 / max(mse, eps));
    if psnr_y > hedef_psnr
        Q = Q + 0.5;
    end
end
end
