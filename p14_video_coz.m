function [kareler, fps] = p14_video_coz(yol, ilerleme)
%P14_VIDEO_COZ  ALICI: .p14v dosyasından videoyu geri oluşturur (sadece dosyayı kullanır).
%
%   [kareler, fps] = p14_video_coz('outputs/xylophone_psnr35.p14v')
%
%   kareler: 1xN hücre, her biri uint8 RGB (16'nın katına kırpılmış boyut)
%   Dosya biçimi p14_video.m içindeki video_dosyasi_yaz'da anlatılıyor.
if nargin < 2, ilerleme = @(k, n) []; end
fid = fopen(yol, 'r');
if fid == -1, error('Dosya bulunamadı: %s', yol); end
temizlik = onCleanup(@() fclose(fid));
imza = fread(fid, 4, 'char=>char')';
if ~strcmp(imza, 'P14V'), error('P14 video dosyası değil: %s', yol); end
baslik = fread(fid, 4, 'int32')';
N = baslik(1);
fps = baslik(2) / 1000;
uzunluk = fread(fid, N, 'int32')';
kareler = cell(1, N);
for k = 1:N
    bit = fread(fid, uzunluk(k), 'int16')';
    kareler{k} = p14_kare_coz(bit);
    if mod(k, 10) == 0 || k == N
        ilerleme(k, N);
    end
end
end
