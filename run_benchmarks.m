%% RUN_BENCHMARKS - Generates the default baseline dataset for P14 GUI
% Produces:
%   ./outputs/default/benchmark_results.csv  (peppers, lighthouse, football x 40/35/30/25 dB)
%   ./outputs/default/bins/*.bin             (compact 8x8 block packetized binary streams)
%
% Uses manual 2D-DCT/IDCT (my_dct2/my_idct2) exclusively — zero built-in dct2/idct2 calls.

clear; clc; close all;

script_dir = fileparts(mfilename('fullpath'));
if isempty(script_dir)
    script_dir = pwd;
end
default_dir = fullfile(script_dir, 'outputs', 'default');
bin_dir     = fullfile(default_dir, 'bins');
if ~exist(default_dir, 'dir'), mkdir(default_dir); end
if ~exist(bin_dir, 'dir'), mkdir(bin_dir); end

%% 1. Manual 2D-DCT / 2D-IDCT Orthonormality & Invertibility Self-Check
rng(42);
max_roundtrip_err = 0;
for t = 1:100
    blk = rand(8, 8);
    rec = my_idct2(my_dct2(blk));
    max_roundtrip_err = max(max_roundtrip_err, max(abs(rec(:) - blk(:))));
end
fprintf('==============================================================\n');
fprintf(' 1. MANUAL DCT/IDCT INVERTIBILITY CHECK (100 random 8x8 blocks)\n');
fprintf('    Max |my_idct2(my_dct2(B)) - B| : %.3e\n', max_roundtrip_err);
fprintf('==============================================================\n');

%% 2. Multi-Image x Multi-Target-PSNR Default Baseline Suite
images  = {'peppers.png', 'lighthouse.png', 'football.jpg'};
targets = [40, 35, 30, 25];

all_res = [];
for ii = 1:numel(images)
    img_name = images{ii};
    [~, base, ~] = fileparts(img_name);
    for tt = 1:numel(targets)
        tgt = targets(tt);
        bin_path = fullfile(bin_dir, sprintf('%s_t%d.bin', base, tgt));
        fprintf('\n>>> Running %s | Target Y-PSNR = %d dB <<<\n', img_name, tgt);
        r = main_p14(img_name, tgt, bin_path, false, 'psnr');
        all_res = [all_res, r]; %#ok<AGROW>
    end
end

%% 3. Export Default Baseline Table to outputs/default/benchmark_results.csv
T = table( ...
    string({all_res.image})', ...
    [all_res.target_y_psnr]', ...
    [all_res.optimal_Q]', ...
    round([all_res.achieved_y_psnr]', 2), ...
    [all_res.total_packets]', ...
    round([all_res.file_bytes]' / 1024, 2), ...
    round([all_res.overhead_pct]', 2), ...
    round([all_res.byte_cr]', 2), ...
    round([all_res.rgb_mse]', 2), ...
    round([all_res.rgb_psnr]', 2), ...
    round([all_res.rgb_ssim]', 4), ...
    [all_res.exact_decode_match]', ...
    'VariableNames', {'Image','Target_Y_dB','Optimal_Q','Achieved_Y_dB','Packets', ...
                      'File_KB','Header_Pct','Byte_CR','RGB_MSE','RGB_PSNR_dB','RGB_SSIM','Exact_Match'});

csv_path = fullfile(default_dir, 'benchmark_results.csv');
writetable(T, csv_path);
fprintf('\n==============================================================\n');
fprintf(' DEFAULT BENCHMARK TABLE SAVED TO:\n   %s\n', csv_path);
fprintf('==============================================================\n');
disp(T);

%% 4. Compact 8x8 Block Packet Protocol Integrity Tests
base_bin = fullfile(bin_dir, 'peppers_t35.bin');
fid = fopen(base_bin, 'r');
orig_stream = fread(fid, inf, '*uint8');
fclose(fid);

fprintf('==============================================================\n');
fprintf(' COMPACT 8x8 BLOCK PACKET INTEGRITY TESTS\n');
fprintf('==============================================================\n');

tmp_bin = fullfile(tempdir, '_p14_fault_test.bin');

% Test A: 1-bit payload corruption -> Checksum failure
s = orig_stream; s(15) = bitxor(s(15), uint8(1));
fid = fopen(tmp_bin, 'w'); fwrite(fid, s, 'uint8'); fclose(fid);
try decode_rle(tmp_bin); catch ME, fprintf('[PASS - Checksum]    %s\n', ME.message); end

% Test B: Corrupted SYNC_ID -> Sync mismatch
s = orig_stream; s(1) = uint8(99);
fid = fopen(tmp_bin, 'w'); fwrite(fid, s, 'uint8'); fclose(fid);
try decode_rle(tmp_bin); catch ME, fprintf('[PASS - Sync ID]     %s\n', ME.message); end

% Test C: Tampered NEXT_PKT_TYPE -> Next-packet mismatch
s = orig_stream;
s(2) = uint8(0 * 16 + 2);
s(12) = uint8(mod(sum(double(s(1:11))), 255));
fid = fopen(tmp_bin, 'w'); fwrite(fid, s, 'uint8'); fclose(fid);
try decode_rle(tmp_bin); catch ME, fprintf('[PASS - Next-Pkt ID] %s\n', ME.message); end

% Test D: Corrupted BLOCK_SEQ -> Out-of-order 8x8 block
s = orig_stream;
blk1_len = double(s(17));
blk1_crc_idx = 13 + 5 + blk1_len * 2;
s(15) = uint8(5);
s(blk1_crc_idx) = uint8(mod(sum(double(s(13 : blk1_crc_idx - 1))), 255));
fid = fopen(tmp_bin, 'w'); fwrite(fid, s, 'uint8'); fclose(fid);
try decode_rle(tmp_bin); catch ME, fprintf('[PASS - Block Seq]   %s\n', ME.message); end

if exist(tmp_bin, 'file'), delete(tmp_bin); end
fprintf('\nDefault baseline generation complete. Launch the GUI with: p14_gui\n');
