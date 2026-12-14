function p14_video_dogrula(goruntu_yolu, hedef_psnr)
%P14_VIDEO_DOGRULA  Hızlı fonksiyonların grubun zinciriyle aynı sonucu verdiğini test eder.
%
%   p14_video_dogrula('images/peppers.png', 35)
%
%   Aynı görüntüyü (1) grubun zincirinden (p14_pipeline) ve (2) hızlı
%   fonksiyonlardan (p14_q_bul, p14_kare_kodla, p14_kare_coz) geçirir;
%   Q'yu, bitstream'i ve geri oluşan görüntüyü karşılaştırır.
if nargin < 1, goruntu_yolu = fullfile('images', 'peppers.png'); end
if nargin < 2, hedef_psnr = 35; end

bin = [tempname '.bin'];
t = tic; s = p14_pipeline(goruntu_yolu, hedef_psnr, bin); t_grup = toc(t);
fid = fopen(bin, 'r'); grup_bit = fread(fid, inf, 'int16')'; fclose(fid); delete(bin);

t = tic;
[Q, ~] = p14_q_bul(s.orijinal, hedef_psnr);
hizli_bit = p14_kare_kodla(s.orijinal, Q);
hizli_rgb = p14_kare_coz(hizli_bit);
t_hizli = toc(t);

fprintf('Q            grup %.1f   hızlı %.1f\n', s.Q, Q);
fprintf('bitstream    grup %d değer   hızlı %d değer   farklı değer: %d\n', ...
        numel(grup_bit), numel(hizli_bit), sum(grup_bit(1:min(end, numel(hizli_bit))) ~= hizli_bit(1:min(end, numel(grup_bit)))));
fark = abs(double(s.geri) - double(hizli_rgb));
fprintf('geri görüntü en büyük piksel farkı: %d   (0 = birebir aynı)\n', max(fark(:)));
fprintf('süre         grup %.2f s   hızlı %.3f s   (%.0f kat)\n', t_grup, t_hizli, t_grup / t_hizli);
end
