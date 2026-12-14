function s = p14_video(video_yolu, hedef_psnr, cikti_klasoru, varg)
%P14_VIDEO  Bir videoyu kare kare P14 ile sıkıştırır, tek .bin'e yazar, alıcıda geri oluşturur.
%
%   s = p14_video('xylophone.mp4', 35)
%   s = p14_video('video.mp4', 30, 'outputs', struct('en_fazla_kare', 60, 'q_her_kare', true))
%
%   Yöntem (Motion-JPEG benzeri, her kare bağımsız):
%     1. Q, ilk karede hedef PSNR'ye göre grubun kuralıyla bulunur (p14_q_bul).
%        q_her_kare = true ise her kare için ayrı aranır (sahne değişen videolar).
%     2. Her kare p14_kare_kodla ile bitstream'e çevrilir (grubun zinciriyle bire bir aynı).
%     3. Tüm kareler tek dosyaya yazılır: <ad>_psnrXX.p14v
%     4. ALICI sadece bu dosyadan videoyu geri oluşturur (p14_video_coz).
%     5. Kare başına PSNR, boyut grafiği, geri video ve yan yana karşılaştırma videosu.
%
%   varg alanları (hepsi isteğe bağlı):
%     en_fazla_kare  : işlenecek en çok kare (varsayılan: hepsi)
%     q_her_kare     : true -> her karede Q ara (varsayılan false)
%     ilerleme       : @(mesaj, oran) arayüz için
%     videolari_yaz  : false -> geri/karşılaştırma videolarını yazma (varsayılan true)

if nargin < 2 || isempty(hedef_psnr), hedef_psnr = 35; end
if nargin < 3 || isempty(cikti_klasoru), cikti_klasoru = 'outputs'; end
if nargin < 4, varg = struct(); end
en_fazla = alan(varg, 'en_fazla_kare', inf);
q_her_kare = alan(varg, 'q_her_kare', false);
ilerleme = alan(varg, 'ilerleme', @(m, o) []);
videolari_yaz = alan(varg, 'videolari_yaz', true);
if ~exist(cikti_klasoru, 'dir'), mkdir(cikti_klasoru); end

%% 1. Videoyu oku
ilerleme('Video okunuyor...', 0);
v = VideoReader(video_yolu);
fps = v.FrameRate;
kareler = {};
while hasFrame(v) && numel(kareler) < en_fazla
    f = readFrame(v);
    if size(f, 3) == 1, f = repmat(f, [1 1 3]); end
    kareler{end + 1} = im2uint8(f); %#ok<AGROW>
end
N = numel(kareler);
if N == 0, error('Videodan kare okunamadı: %s', video_yolu); end
[satir, sutun, ~] = size(kareler{1});
if satir < 16 || sutun < 16, error('Kare en az 16x16 olmalı (%dx%d).', satir, sutun); end
pad_r = floor(satir / 16) * 16;
pad_c = floor(sutun / 16) * 16;

%% 2. VERİCİ: her kareyi kodla
t_kod = tic;
Q_kare = zeros(1, N);
bitler = cell(1, N);
Q = p14_q_bul(kareler{1}, hedef_psnr);
for k = 1:N
    if q_her_kare && k > 1
        Q = p14_q_bul(kareler{k}, hedef_psnr);
    end
    Q_kare(k) = Q;
    bitler{k} = p14_kare_kodla(kareler{k}, Q);
    if mod(k, 10) == 0 || k == N
        ilerleme(sprintf('Kodlanıyor: kare %d / %d', k, N), 0.05 + 0.45 * k / N);
    end
end
sure_kod = toc(t_kod);

[~, ad] = fileparts(video_yolu);
bin_yolu = fullfile(cikti_klasoru, sprintf('%s_psnr%g.p14v', ad, hedef_psnr));
video_dosyasi_yaz(bin_yolu, bitler, fps, satir, sutun);

%% 3. ALICI: sadece .p14v dosyasından geri oluştur
ilerleme('Alıcı: dosyadan çözülüyor...', 0.55);
t_coz = tic;
[geri, fps_alinan] = p14_video_coz(bin_yolu, @(k, n) ilerleme(sprintf('Çözülüyor: kare %d / %d', k, n), 0.55 + 0.35 * k / n));
sure_coz = toc(t_coz);

%% 4. Kalite ve oran
psnr_kare = zeros(1, N);
bayt_kare = cellfun(@numel, bitler) * 2;               % int16 = 2 bayt
for k = 1:N
    orj = double(kareler{k}(1:pad_r, 1:pad_c, :));
    mse = mean((orj(:) - double(geri{k}(:))) .^ 2);
    psnr_kare(k) = 10 * log10(255 ^ 2 / max(mse, eps));
end
dosya = dir(bin_yolu);
ham_bayt = satir * sutun * 3 * N;

s = struct();
s.video_yolu    = video_yolu;
s.bin_yolu      = bin_yolu;
s.kare_sayisi   = N;
s.fps           = fps_alinan;
s.boyut         = [satir, sutun];
s.islenen_boyut = [pad_r, pad_c];
s.hedef_psnr    = hedef_psnr;
s.Q_kare        = Q_kare;
s.psnr_kare     = psnr_kare;
s.bayt_kare     = bayt_kare;
s.psnr_ort      = mean(psnr_kare);
s.psnr_min      = min(psnr_kare);
s.dosya_bayt    = dosya.bytes;
s.ham_bayt      = ham_bayt;
s.cr            = ham_bayt / dosya.bytes;
s.bit_hizi_kbps = dosya.bytes * 8 / (N / fps) / 1000;
s.bpp           = dosya.bytes * 8 / (pad_r * pad_c * N);
s.sure_kod      = sure_kod;
s.sure_coz      = sure_coz;
s.orijinal      = kareler;
s.geri          = geri;

%% 5. Grafik ve videolar
ilerleme('Grafik ve videolar yazılıyor...', 0.92);
s.grafik_yolu = fullfile(cikti_klasoru, sprintf('%s_psnr%g_kareler.png', ad, hedef_psnr));
grafik_ciz(s, s.grafik_yolu);
if videolari_yaz
    s.geri_video = fullfile(cikti_klasoru, sprintf('%s_psnr%g_geri.avi', ad, hedef_psnr));
    s.karsilastirma_video = fullfile(cikti_klasoru, sprintf('%s_psnr%g_yanyana.avi', ad, hedef_psnr));
    video_yaz(s.geri_video, geri, fps);
    ayrac = zeros(pad_r, 8, 3, 'uint8');
    yan = cellfun(@(o, g) [o(1:pad_r, 1:pad_c, :), ayrac, g], kareler, geri, 'UniformOutput', false);
    video_yaz(s.karsilastirma_video, yan, fps);
end

ozet_yaz(s);
ilerleme('Bitti.', 1);
end


function video_dosyasi_yaz(yol, bitler, fps, satir, sutun)
% .p14v biçimi (hepsi little-endian):
%   'P14V' (4 bayt) | int32: kare sayısı, fps*1000, satır, sütun | int32: her karenin değer sayısı
%   | int16: karelerin bitstream'leri art arda (her biri p14_kare_kodla biçiminde)
tum = [bitler{:}];
if any(tum ~= round(tum)) || max(abs(tum)) > 32767
    error('Bitstream int16 aralığına sığmıyor (en büyük %g).', max(abs(tum)));
end
fid = fopen(yol, 'w');
if fid == -1, error('Dosya oluşturulamadı: %s', yol); end
fwrite(fid, 'P14V', 'char');
fwrite(fid, [numel(bitler), round(fps * 1000), satir, sutun], 'int32');
fwrite(fid, cellfun(@numel, bitler), 'int32');
fwrite(fid, tum, 'int16');
fclose(fid);
end


function grafik_ciz(s, yol)
f = figure('Visible', 'off', 'Position', [100 100 900 600]);
t = tiledlayout(f, 2, 1);
title(t, sprintf('%s  -  hedef %g dB, %d kare, oran %.1fx, %.0f kbit/s', ...
      dosya_adi(s.video_yolu), s.hedef_psnr, s.kare_sayisi, s.cr, s.bit_hizi_kbps), 'Interpreter', 'none');
nexttile(t);
plot(s.psnr_kare, 'LineWidth', 1.5); hold on;
yline(s.hedef_psnr, '--', 'hedef (Y kanalında aranır)');
ylabel('PSNR (dB, RGB)'); grid on;
nexttile(t);
bar(s.bayt_kare / 1024);
ylabel('kare boyutu (KB)'); xlabel('kare'); grid on;
exportgraphics(f, yol);
close(f);
end


function video_yaz(yol, kareler, fps)
% Sıkıştırmasız AVI: P14'ün çıktısı üstüne ikinci bir kayıp eklenmesin.
w = VideoWriter(yol, 'Uncompressed AVI');
w.FrameRate = fps;
open(w);
for k = 1:numel(kareler)
    writeVideo(w, kareler{k});
end
close(w);
end


function ozet_yaz(s)
fprintf('\n================ P14 VİDEO =================\n');
fprintf('Video        : %s (%dx%d, %d kare, %.1f fps)\n', dosya_adi(s.video_yolu), s.boyut(2), s.boyut(1), s.kare_sayisi, s.fps);
fprintf('Q            : %s\n', q_metni(s.Q_kare));
fprintf('PSNR (RGB)   : ortalama %.2f dB, en düşük %.2f dB (hedef %g dB Y kanalında; RGB 4:2:0 yüzünden daha düşük)\n', s.psnr_ort, s.psnr_min, s.hedef_psnr);
fprintf('Boyut        : %.1f KB (ham %.1f KB) -> oran %.1fx, %.2f bit/piksel\n', s.dosya_bayt / 1024, s.ham_bayt / 1024, s.cr, s.bpp);
fprintf('Bit hızı     : %.0f kbit/s\n', s.bit_hizi_kbps);
fprintf('Süre         : kodlama %.1f s, çözme %.1f s (%.0f kare/s)\n', s.sure_kod, s.sure_coz, s.kare_sayisi / (s.sure_kod + s.sure_coz));
fprintf('Dosya        : %s\n', s.bin_yolu);
fprintf('============================================\n');
end


function m = q_metni(Q)
if all(Q == Q(1))
    m = sprintf('%.1f (ilk karede bulundu, tüm karelere aynı)', Q(1));
else
    m = sprintf('%.1f - %.1f (her karede ayrı arandı)', min(Q), max(Q));
end
end


function a = dosya_adi(yol)
[~, ad, uz] = fileparts(yol);
a = [ad uz];
end


function d = alan(st, ad, varsayilan)
if isfield(st, ad) && ~isempty(st.(ad))
    d = st.(ad);
else
    d = varsayilan;
end
end
