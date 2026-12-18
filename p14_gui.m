function varargout = p14_gui()
% P14_GUI Interactive MATLAB GUI for EE451 P14 - DCT-Based Image Compression System
%   Launch from MATLAB Command Window inside "P14 - DCT-Based Image Compression":
%       >> p14_gui
%
%   Features:
%     - Left panel : Input Image (top) & Reconstructed Image (bottom)
%     - Right panel: CR vs. RGB PSNR (top) & CR vs. RGB SSIM (bottom)
%                    Preloaded from outputs/default/benchmark_results.csv (peppers, lighthouse, football)
%     - Modes      : Target Y-PSNR (dB), Target end-to-end RGB-PSNR (dB) OR Direct Q Factor
%     - Custom img : Appends full 4-point (40/35/30/25 dB) curve onto both plots + highlights active point
%     - Summary bar: Single-row live table with image, mode/target, Q, 8x8 packets, size, CR, PSNR, SSIM
%     - Auto-export: Saves 5 figures silently into outputs/<image_name>/ on every run:
%                    1) stage1_ycbcr_subsampling.png
%                    2) stage1_manual_2d_dct.png
%                    3) stage1_quantization_effect.png
%                    4) stage3_<image_name>_psnr_ssim.png
%                    5) multi_image_rate_distortion.png

script_dir = fileparts(mfilename('fullpath'));
if isempty(script_dir)
    script_dir = pwd;
end
addpath(script_dir);

default_dir = fullfile(script_dir, 'outputs', 'default');
default_csv = fullfile(default_dir, 'benchmark_results.csv');
default_bin_dir = fullfile(default_dir, 'bins');

if ~exist(default_csv, 'file')
    error('p14_gui: Default benchmark CSV not found at %s. Run run_benchmarks first.', default_csv);
end

% Load fixed default baseline CSV (peppers.png, lighthouse.png, football.jpg)
default_tbl = readtable(default_csv, 'TextType', 'string');

% Application state shared across nested callbacks
state.script_dir      = script_dir;
state.default_dir     = default_dir;
state.default_bin_dir = default_bin_dir;
state.default_tbl     = default_tbl;
state.default_names   = {'peppers.png', 'lighthouse.png', 'football.jpg'};
state.default_labels  = {'peppers.png (384x512)', 'lighthouse.png (640x480)', 'football.jpg (256x320)'};
state.default_colors  = [0.00 0.35 0.65; 0.80 0.25 0.10; 0.15 0.55 0.25];
state.default_markers = {'-o', '-s', '-^'};

state.custom_palette  = [0.49 0.18 0.56; 0.00 0.58 0.62; 0.85 0.33 0.55; 0.82 0.55 0.00; 0.25 0.25 0.25];
state.custom_markers  = {'-d', '-p', '-h', '-v', '->'};
state.custom_curves   = struct('key', {}, 'label', {}, 'cr', {}, 'psnr', {}, 'ssim', {}, 'color', {}, 'marker', {});

state.current_path    = 'peppers.png';
state.current_name    = 'peppers.png';
state.active_point    = []; % struct('cr', ..., 'psnr', ..., 'ssim', ..., 'label', ...)
state.last_out_dir    = '';

%% ==================== BUILD UI FIGURE & LAYOUT ====================
fig = uifigure( ...
    'Name', 'EE451 P14 - DCT-Based Image Compression Studio', ...
    'Position', [70 40 1340 820], ...
    'Color', [0.96 0.97 0.98]);
try theme(fig, 'light'); catch, end

root_grid = uigridlayout(fig, [3, 1]);
root_grid.RowHeight = {56, '1x', 74};
root_grid.Padding = [10 10 10 10];
root_grid.RowSpacing = 8;

% --- 1. TOP CONTROL BAR ---
ctrl_panel = uipanel(root_grid, 'BackgroundColor', [1 1 1], 'BorderType', 'line');
ctrl_grid = uigridlayout(ctrl_panel, [1, 8]);
ctrl_grid.ColumnWidth = {108, 155, 200, 96, 134, 106, 106, '1x'};
ctrl_grid.Padding = [10 8 10 8];
ctrl_grid.ColumnSpacing = 8;

btn_load = uibutton(ctrl_grid, 'push', ...
    'Text', 'Load Image', ...
    'FontWeight', 'bold', ...
    'BackgroundColor', [0.94 0.96 0.98], ...
    'FontColor', [0.10 0.15 0.22], ...
    'ButtonPushedFcn', @onLoadImage);

lbl_file = uilabel(ctrl_grid, ...
    'Text', 'peppers.png', ...
    'FontWeight', 'bold', ...
    'FontColor', [0.05 0.25 0.48], ...
    'Tooltip', 'peppers.png (Default)');

dd_mode = uidropdown(ctrl_grid, ...
    'Items', {'Target Y-PSNR (dB) [0=Auto]', 'Target RGB-PSNR (dB) [0=Auto]', 'Direct Q Factor [0=Auto]'}, ...
    'ItemsData', {'psnr', 'rgb', 'q'}, ...
    'Value', 'psnr', ...
    'FontWeight', 'bold', ...
    'ValueChangedFcn', @onModeChanged);

ef_val = uieditfield(ctrl_grid, 'numeric', ...
    'Value', 35, ...
    'Limits', [0 55], ...
    'ValueDisplayFormat', '%.1f dB', ...
    'FontWeight', 'bold', ...
    'HorizontalAlignment', 'center', ...
    'Tooltip', 'Enter 0 for Auto-Optimal Q (best CR & quality balance), or 10-55 dB', ...
    'ValueChangedFcn', @onValueChanged);

btn_run = uibutton(ctrl_grid, 'push', ...
    'Text', 'Run Compression', ...
    'FontWeight', 'bold', ...
    'BackgroundColor', [0.00 0.42 0.72], ...
    'FontColor', [1 1 1], ...
    'ButtonPushedFcn', @onRunCompression);

btn_reset = uibutton(ctrl_grid, 'push', ...
    'Text', 'Reset Curves', ...
    'BackgroundColor', [0.97 0.94 0.94], ...
    'FontColor', [0.55 0.15 0.15], ...
    'ButtonPushedFcn', @onResetCurves);

btn_open = uibutton(ctrl_grid, 'push', ...
    'Text', 'Open Output', ...
    'Enable', 'off', ...
    'BackgroundColor', [0.93 0.97 0.94], ...
    'FontColor', [0.10 0.42 0.20], ...
    'ButtonPushedFcn', @onOpenOutput);

lbl_status = uilabel(ctrl_grid, ...
    'Text', 'Initializing default baseline...', ...
    'HorizontalAlignment', 'right', ...
    'FontColor', [0.25 0.30 0.36], ...
    'FontSize', 11);

% --- 2. MAIN TWO-COLUMN CONTENT AREA ---
main_grid = uigridlayout(root_grid, [1, 2]);
main_grid.ColumnWidth = {'9x', '11x'};
main_grid.Padding = [0 0 0 0];
main_grid.ColumnSpacing = 10;

% Left Column: Input Image (top) & Reconstructed Image (bottom)
left_panel = uipanel(main_grid, 'Title', 'Image Preview (Manual DCT & Compact 8x8 Packets)', ...
    'FontWeight', 'bold', 'BackgroundColor', [1 1 1], 'ForegroundColor', [0.10 0.15 0.22]);
left_grid = uigridlayout(left_panel, [2, 1]);
left_grid.RowHeight = {'1x', '1x'};
left_grid.Padding = [8 6 8 6];
left_grid.RowSpacing = 6;

ax_in = uiaxes(left_grid);
ax_in.XTick = []; ax_in.YTick = []; ax_in.Box = 'on';
ax_in.Color = [0.98 0.98 0.98];
ax_in.Toolbar.Visible = 'off';
title(ax_in, 'Input Image', 'FontWeight', 'bold', 'FontSize', 11, 'Color', [0.1 0.1 0.1]);

ax_rec = uiaxes(left_grid);
ax_rec.XTick = []; ax_rec.YTick = []; ax_rec.Box = 'on';
ax_rec.Color = [0.98 0.98 0.98];
ax_rec.Toolbar.Visible = 'off';
title(ax_rec, 'Reconstructed Image', 'FontWeight', 'bold', 'FontSize', 11, 'Color', [0.1 0.1 0.1]);

% Right Column: PSNR (top) & SSIM (bottom) Rate-Distortion Curves
right_panel = uipanel(main_grid, 'Title', 'Multi-Image Rate-Distortion Analysis (Default Baseline + Custom Input)', ...
    'FontWeight', 'bold', 'BackgroundColor', [1 1 1], 'ForegroundColor', [0.10 0.15 0.22]);
right_grid = uigridlayout(right_panel, [2, 1]);
right_grid.RowHeight = {'1x', '1x'};
right_grid.Padding = [10 8 10 8];
right_grid.RowSpacing = 10;

ax_psnr = uiaxes(right_grid);
ax_psnr.Color = [1 1 1];
ax_psnr.XColor = [0.1 0.1 0.1];
ax_psnr.YColor = [0.1 0.1 0.1];

ax_ssim = uiaxes(right_grid);
ax_ssim.Color = [1 1 1];
ax_ssim.XColor = [0.1 0.1 0.1];
ax_ssim.YColor = [0.1 0.1 0.1];

% --- 3. BOTTOM SINGLE-ROW SUMMARY TABLE ---
tbl_summary = uitable(root_grid, ...
    'ColumnName', {'Görsel', 'Hedef Y / Mod', 'Opt. Q', '8x8 Paket Sayısı', ...
                   'Boyut (KB)', 'Byte CR', 'RGB PSNR (dB)', 'RGB SSIM'}, ...
    'RowName', {}, ...
    'ColumnWidth', {'2x', '2x', '1x', '2x', '1x', '1x', '2x', '1x'}, ...
    'ColumnEditable', false, ...
    'FontSize', 11.5);

%% ==================== INITIALIZE DEFAULT BASELINE VIEW ====================
initializeDefaultView();

if nargout > 0
    api.fig = fig;
    api.loadImage = @loadImageFromPath;
    api.setModeAndValue = @setModeAndValue;
    api.run = @runActiveCompression;
    api.reset = @resetCustomCurves;
    api.getState = @() state;
    api.getSummaryData = @() tbl_summary.Data;
    varargout{1} = api;
end

%% ==================== NESTED CALLBACKS & HELPERS ====================

    function initializeDefaultView()
        % Show default peppers.png (Target 35 dB, Q = 3.20) immediately from outputs/default/
        row_idx = find(state.default_tbl.Image == "peppers.png" & state.default_tbl.Target_Y_dB == 35, 1);
        def_bin = fullfile(state.default_bin_dir, 'peppers_t35.bin');

        orig_rgb = readRgbSafe('peppers.png');
        [orig_r, orig_c, ~] = size(orig_rgb);
        pad_r = floor(orig_r / 16) * 16;
        pad_c = floor(orig_c / 16) * 16;
        orig_proc = orig_rgb(1:pad_r, 1:pad_c, :);

        imshow(im2uint8(orig_proc), 'Parent', ax_in);
        title(ax_in, sprintf('Input Image: peppers.png (%dx%d)', pad_r, pad_c), ...
            'FontWeight', 'bold', 'FontSize', 11, 'Color', [0.1 0.1 0.1]);

        if exist(def_bin, 'file') && ~isempty(row_idx)
            % Instant decode from pre-generated default .bin (no startup delay!)
            [Ys, Cbs, Crs, pr, pc, qrx] = decode_rle(def_bin);
            [Yq, Cbq, Crq] = inverse_zigzag(Ys, Cbs, Crs, pr, pc);
            [Yr, Cbr, Crr] = apply_inverse_dct(Yq, Cbq, Crq, qrx);
            rec_rgb = reconstruct_image(Yr, Cbr, Crr, orig_r, orig_c);

            r_row = state.default_tbl(row_idx, :);
            imshow(im2uint8(rec_rgb), 'Parent', ax_rec);
            title(ax_rec, sprintf('Reconstructed (Q = %.2f | CR = %.2fx | PSNR = %.2f dB | SSIM = %.4f)', ...
                r_row.Optimal_Q, r_row.Byte_CR, r_row.RGB_PSNR_dB, r_row.RGB_SSIM), ...
                'FontWeight', 'bold', 'FontSize', 10.5, 'Color', [0.1 0.1 0.1]);

            state.active_point = struct( ...
                'cr', r_row.Byte_CR, ...
                'psnr', r_row.RGB_PSNR_dB, ...
                'ssim', r_row.RGB_SSIM, ...
                'label', sprintf('Active: peppers.png (Q=%.2f, CR=%.2fx)', r_row.Optimal_Q, r_row.Byte_CR));

            updateSummaryTable('peppers.png', ...
                sprintf('35 dB (Y: %.2f dB)', r_row.Achieved_Y_dB), ...
                r_row.Optimal_Q, r_row.Packets, r_row.File_KB, ...
                r_row.Byte_CR, r_row.RGB_PSNR_dB, r_row.RGB_SSIM);
        end

        renderRateDistortionPlots(ax_psnr, ax_ssim);
        lbl_status.Text = 'Ready | Default baseline loaded (peppers.png, 35 dB)';
    end

    function onLoadImage(~, ~)
        [fname, fpath] = uigetfile( ...
            {'*.png;*.jpg;*.jpeg;*.bmp;*.tif;*.tiff', 'Image Files (*.png, *.jpg, *.bmp, *.tif)'}, ...
            'Select an Input Image');
        if isequal(fname, 0)
            return;
        end
        loadImageFromPath(fullfile(fpath, fname));
    end

    function loadImageFromPath(full_img_path)
        [~, nm, ext] = fileparts(full_img_path);
        img_name = [nm, ext];
        try
            orig_rgb = readRgbSafe(full_img_path);
        catch ME
            uialert(fig, sprintf('Could not load image:\n%s', ME.message), 'Image Load Error');
            return;
        end

        [r, c, ~] = size(orig_rgb);
        pad_r = floor(r / 16) * 16;
        pad_c = floor(c / 16) * 16;
        if pad_r < 16 || pad_c < 16
            uialert(fig, 'Image dimensions must be at least 16x16 pixels.', 'Invalid Image Size');
            return;
        end

        state.current_path = full_img_path;
        state.current_name = img_name;
        lbl_file.Text = img_name;
        lbl_file.Tooltip = full_img_path;

        imshow(im2uint8(orig_rgb(1:pad_r, 1:pad_c, :)), 'Parent', ax_in);
        title(ax_in, sprintf('Input Image: %s (%dx%d)', img_name, pad_r, pad_c), ...
            'FontWeight', 'bold', 'FontSize', 11, 'Color', [0.1 0.1 0.1], 'Interpreter', 'none');

        lbl_status.Text = sprintf('Loaded %s — select dB or Q and click Run', img_name);
    end

    function onModeChanged(~, ~)
        if any(strcmp(dd_mode.Value, {'psnr', 'rgb'}))
            ef_val.Limits = [0 55];
            if strcmp(dd_mode.Value, 'rgb')
                ef_val.Value = 30;
            else
                ef_val.Value = 35;
            end
            ef_val.ValueDisplayFormat = '%.1f dB';
            ef_val.Tooltip = 'Enter 0 for Auto-Optimal Q (best CR & quality balance), or 10-55 dB';
        else
            ef_val.Limits = [0 100];
            ef_val.Value = 3.2;
            ef_val.ValueDisplayFormat = 'Q = %.2f';
            ef_val.Tooltip = 'Enter 0 for Auto-Optimal Q (best CR & quality balance), or 0.05-100';
        end
    end

    function onValueChanged(~, ~)
        if ef_val.Value == 0
            lbl_status.Text = '0 selected -> Auto-Optimal Q (best CR / Quality knee point)';
        end
    end

    function setModeAndValue(mode_str, val)
        dd_mode.Value = mode_str;
        onModeChanged();
        ef_val.Value = val;
        onValueChanged();
    end

    function onRunCompression(~, ~)
        runActiveCompression(false);
    end

    function runActiveCompression(silent_mode)
        if nargin < 1, silent_mode = false; end

        mode_str  = dd_mode.Value;
        param_val = ef_val.Value;
        is_auto   = (param_val == 0);
        img_path  = state.current_path;
        img_name  = state.current_name;

        % Validate non-zero bounds cleanly
        if ~is_auto
            if any(strcmp(mode_str, {'psnr', 'rgb'})) && param_val < 10
                param_val = 10;
                ef_val.Value = 10;
            elseif strcmp(mode_str, 'q') && param_val < 0.05
                param_val = 0.05;
                ef_val.Value = 0.05;
            end
        end

        btn_run.Enable = 'off';
        btn_load.Enable = 'off';
        if is_auto
            lbl_status.Text = sprintf('Auto-Optimizing Q for %s...', img_name);
        else
            lbl_status.Text = sprintf('Processing %s...', img_name);
        end
        drawnow;

        dlg = [];
        if ~silent_mode
            dlg = uiprogressdlg(fig, 'Title', 'P14 Compression Pipeline', ...
                'Message', sprintf('Running Stage 1 (Manual 2D-DCT) on %s...', img_name), ...
                'Value', 0.10);
        end
        cleanup_obj = onCleanup(@() cleanupRunState(dlg)); %#ok<NASGU>

        try
            % 1. Stage 1 Preprocessing & Manual 2D-DCT (computed once, reused across sweeps)
            [Y, Cb_sub, Cr_sub, orig_r, orig_c, img_rgb_proc] = init_encoder(img_path, false);
            [Y_dct, Cb_dct, Cr_dct] = apply_2d_dct(Y, Cb_sub, Cr_sub, false);
            [pad_r, pad_c] = size(Y);

            is_default_img = any(strcmpi(img_name, state.default_names));
            curve_key = lower(char(img_path));
            already_cached = ~isempty(state.custom_curves) && any(strcmp({state.custom_curves.key}, curve_key));

            if is_auto
                % 2A. AUTO-OPTIMAL MODE (0): Monotonic 6-point knee-point search (CR + PSNR + SSIM)
                cand_targets = [40, 37, 35, 32, 30, 25];
                n_cand = numel(cand_targets);
                cand_res  = cell(1, n_cand);
                cand_rec  = cell(1, n_cand);
                cand_ssim = cell(1, n_cand);
                cand_yq   = cell(1, n_cand);
                prev_Q = 0.2;

                for k = 1:n_cand
                    if ~isempty(dlg)
                        dlg.Value = 0.15 + 0.65 * (k - 1) / n_cand;
                        dlg.Message = sprintf('Auto-Optimal search for %s (%d/%d: evaluating %d dB)...', ...
                            img_name, k, n_cand, cand_targets(k));
                    end
                    [r_k, rec_k, smap_k, yq_k] = runFromDct( ...
                        img_path, Y, Cb_sub, Cr_sub, Y_dct, Cb_dct, Cr_dct, orig_r, orig_c, ...
                        cand_targets(k), 'psnr', prev_Q);
                    cand_res{k}  = r_k;
                    cand_rec{k}  = rec_k;
                    cand_ssim{k} = smap_k;
                    cand_yq{k}   = yq_k;
                    prev_Q = r_k.optimal_Q;
                end

                % Normalized 3D Utopia-Point (Knee) Selection: minimizes distance to (CR=1, PSNR=1, SSIM=1)
                crs   = cellfun(@(s) s.byte_cr,  cand_res);
                psnrs = cellfun(@(s) s.rgb_psnr, cand_res);
                ssims = cellfun(@(s) s.rgb_ssim, cand_res);

                n_cr   = normalize01(crs);
                n_psnr = normalize01(psnrs);
                n_ssim = normalize01(ssims);
                utopia_dist = sqrt((1 - n_cr).^2 + (1 - n_psnr).^2 + (1 - n_ssim).^2);
                [~, best_idx] = min(utopia_dist);

                res_active = cand_res{best_idx};
                rec_rgb    = cand_rec{best_idx};
                ssim_map   = cand_ssim{best_idx};
                Y_q_act    = cand_yq{best_idx};

                % Reuse [40, 35, 30, 25] subset (indices 1, 3, 5, 6) for custom R-D curve without recomputing!
                if ~is_default_img && ~already_cached
                    rd_idx = [1, 3, 5, 6];
                    addCustomCurve(curve_key, img_name, pad_r, pad_c, crs(rd_idx), psnrs(rd_idx), ssims(rd_idx));
                end
            else
                % 2B. STANDARD MODE (User-specified Target Y-PSNR or Direct Q)
                if ~isempty(dlg)
                    dlg.Value = 0.25;
                    dlg.Message = sprintf('Quantizing, packing 8x8 blocks & decoding (%s)...', img_name);
                end
                [res_active, rec_rgb, ssim_map, Y_q_act] = runFromDct( ...
                    img_path, Y, Cb_sub, Cr_sub, Y_dct, Cb_dct, Cr_dct, orig_r, orig_c, param_val, mode_str, 0.2);

                % If custom image not yet on the Rate-Distortion plots, compute its full 4-point curve monotonically
                if ~is_default_img && ~already_cached
                    sweep_targets = [40, 35, 30, 25];
                    cr_vec   = zeros(1, numel(sweep_targets));
                    psnr_vec = zeros(1, numel(sweep_targets));
                    ssim_vec = zeros(1, numel(sweep_targets));
                    prev_Q   = 0.2;

                    for k = 1:numel(sweep_targets)
                        if ~isempty(dlg)
                            dlg.Value = 0.30 + 0.50 * (k - 1) / numel(sweep_targets);
                            dlg.Message = sprintf('Building full R-D curve for %s (%d/4: Target %d dB)...', ...
                                img_name, k, sweep_targets(k));
                        end
                        r_sw = runFromDct( ...
                            img_path, Y, Cb_sub, Cr_sub, Y_dct, Cb_dct, Cr_dct, orig_r, orig_c, ...
                            sweep_targets(k), 'psnr', prev_Q);
                        cr_vec(k)   = r_sw.byte_cr;
                        psnr_vec(k) = r_sw.rgb_psnr;
                        ssim_vec(k) = r_sw.rgb_ssim;
                        prev_Q = r_sw.optimal_Q;
                    end

                    addCustomCurve(curve_key, img_name, pad_r, pad_c, cr_vec, psnr_vec, ssim_vec);
                end
            end

            % Update Left Images
            imshow(im2uint8(img_rgb_proc), 'Parent', ax_in);
            title(ax_in, sprintf('Input Image: %s (%dx%d)', img_name, pad_r, pad_c), ...
                'FontWeight', 'bold', 'FontSize', 11, 'Color', [0.1 0.1 0.1], 'Interpreter', 'none');

            imshow(im2uint8(rec_rgb), 'Parent', ax_rec);
            if is_auto
                rec_prefix = 'Auto-Optimal';
            else
                rec_prefix = 'Reconstructed';
            end
            title(ax_rec, sprintf('%s (Q = %.2f | CR = %.2fx | PSNR = %.2f dB | SSIM = %.4f)', ...
                rec_prefix, res_active.optimal_Q, res_active.byte_cr, res_active.rgb_psnr, res_active.rgb_ssim), ...
                'FontWeight', 'bold', 'FontSize', 10.5, 'Color', [0.1 0.1 0.1]);

            % 4. Highlight Active Operating Point (with both Q & CR!) & Refresh Right Graphs
            if is_auto
                active_lbl = sprintf('Active: %s (Auto Q=%.2f, CR=%.2fx)', img_name, res_active.optimal_Q, res_active.byte_cr);
            else
                active_lbl = sprintf('Active: %s (Q=%.2f, CR=%.2fx)', img_name, res_active.optimal_Q, res_active.byte_cr);
            end
            state.active_point = struct( ...
                'cr', res_active.byte_cr, ...
                'psnr', res_active.rgb_psnr, ...
                'ssim', res_active.rgb_ssim, ...
                'label', active_lbl);

            renderRateDistortionPlots(ax_psnr, ax_ssim);

            % 5. Update Single-Row Bottom Summary Table
            if is_auto
                mode_disp = sprintf('Auto-Optimal (Y: %.2f dB)', res_active.achieved_y_psnr);
            elseif strcmp(mode_str, 'psnr')
                mode_disp = sprintf('Y target %.1f dB (Y: %.2f dB)', param_val, res_active.achieved_y_psnr);
            elseif strcmp(mode_str, 'rgb')
                mode_disp = sprintf('RGB target %.1f dB (Y: %.2f dB)', param_val, res_active.achieved_y_psnr);
            else
                mode_disp = sprintf('Direct Q (Y: %.2f dB)', res_active.achieved_y_psnr);
            end
            updateSummaryTable(img_name, mode_disp, ...
                res_active.optimal_Q, res_active.total_packets, ...
                res_active.file_bytes / 1024, res_active.byte_cr, ...
                res_active.rgb_psnr, res_active.rgb_ssim);

            % 6. Silently Export 5 Figures into outputs/<clean_image_name>/
            if ~isempty(dlg)
                dlg.Value = 0.88;
                dlg.Message = sprintf('Exporting 5 figures to outputs/%s/ ...', sanitizeFolderName(img_name));
            end
            saved_dir = exportFiveOutputs(img_name, img_rgb_proc, Y, Cb_sub, Cr_sub, ...
                Y_dct, Y_q_act, res_active, rec_rgb, ssim_map);

            state.last_out_dir = saved_dir;
            btn_open.Enable = 'on';
            [~, folder_short] = fileparts(saved_dir);
            if is_auto
                lbl_status.Text = sprintf('Auto Q=%.2f (CR=%.2fx) | Saved -> outputs/%s/', ...
                    res_active.optimal_Q, res_active.byte_cr, folder_short);
            else
                lbl_status.Text = sprintf('Done! Saved 5 figures -> outputs/%s/', folder_short);
            end

            if ~isempty(dlg)
                dlg.Value = 1.0;
            end

        catch ME
            lbl_status.Text = 'Error during compression (see alert)';
            if ~silent_mode
                uialert(fig, sprintf('Pipeline error:\n%s', ME.message), 'Execution Error');
            else
                rethrow(ME);
            end
        end
    end

    function addCustomCurve(curve_key, img_name, pad_r, pad_c, cr_vec, psnr_vec, ssim_vec)
        cidx = mod(numel(state.custom_curves), size(state.custom_palette, 1)) + 1;
        midx = mod(numel(state.custom_curves), numel(state.custom_markers)) + 1;
        new_curve = struct( ...
            'key', curve_key, ...
            'label', sprintf('%s (%dx%d)', img_name, pad_r, pad_c), ...
            'cr', cr_vec, ...
            'psnr', psnr_vec, ...
            'ssim', ssim_vec, ...
            'color', state.custom_palette(cidx, :), ...
            'marker', state.custom_markers{midx});
        state.custom_curves(end + 1) = new_curve;
    end

    function cleanupRunState(dlg)
        if ~isempty(dlg) && isvalid(dlg)
            close(dlg);
        end
        if isvalid(btn_run), btn_run.Enable = 'on'; end
        if isvalid(btn_load), btn_load.Enable = 'on'; end
    end

    function onResetCurves(~, ~)
        resetCustomCurves();
    end

    function resetCustomCurves()
        state.custom_curves = state.custom_curves([]);
        state.active_point  = [];
        renderRateDistortionPlots(ax_psnr, ax_ssim);
        lbl_status.Text = 'Custom curves cleared — showing default baseline';
    end

    function onOpenOutput(~, ~)
        if ~isempty(state.last_out_dir) && exist(state.last_out_dir, 'dir')
            winopen(state.last_out_dir);
        end
    end

    function updateSummaryTable(img_name, mode_str, opt_Q, total_pkts, file_kb, byte_cr, rgb_psnr, rgb_ssim)
        tbl_summary.Data = { ...
            char(img_name), ...
            char(mode_str), ...
            sprintf('%.2f', opt_Q), ...
            sprintf('%d', total_pkts), ...
            sprintf('%.2f KB', file_kb), ...
            sprintf('%.2fx', byte_cr), ...
            sprintf('%.2f dB', rgb_psnr), ...
            sprintf('%.4f', rgb_ssim)};
    end

    function renderRateDistortionPlots(target_ax_psnr, target_ax_ssim)
        % --- Top Plot: CR vs. RGB PSNR ---
        cla(target_ax_psnr);
        hold(target_ax_psnr, 'on');
        grid(target_ax_psnr, 'on');
        box(target_ax_psnr, 'on');

        for ii = 1:numel(state.default_names)
            mask = state.default_tbl.Image == string(state.default_names{ii});
            sub = state.default_tbl(mask, :);
            plot(target_ax_psnr, sub.Byte_CR, sub.RGB_PSNR_dB, state.default_markers{ii}, ...
                'Color', state.default_colors(ii, :), ...
                'LineWidth', 1.8, 'MarkerSize', 6, ...
                'MarkerFaceColor', state.default_colors(ii, :), ...
                'DisplayName', state.default_labels{ii});
        end

        for cc = 1:numel(state.custom_curves)
            cv = state.custom_curves(cc);
            plot(target_ax_psnr, cv.cr, cv.psnr, cv.marker, ...
                'Color', cv.color, 'LineWidth', 2.2, 'MarkerSize', 7, ...
                'MarkerFaceColor', cv.color, 'DisplayName', cv.label);
        end

        if ~isempty(state.active_point)
            ap = state.active_point;
            plot(target_ax_psnr, ap.cr, ap.psnr, 'p', ...
                'MarkerSize', 12, 'MarkerEdgeColor', [0 0 0], ...
                'MarkerFaceColor', [1.00 0.82 0.10], 'LineWidth', 1.2, ...
                'DisplayName', ap.label);
        end

        xlabel(target_ax_psnr, 'Byte-Based Compression Ratio (CR, Compact 8x8 Block Packets)', ...
            'FontWeight', 'bold', 'FontSize', 10, 'Color', [0.1 0.1 0.1]);
        ylabel(target_ax_psnr, 'End-to-End RGB PSNR (dB)', ...
            'FontWeight', 'bold', 'FontSize', 10, 'Color', [0.1 0.1 0.1]);
        title(target_ax_psnr, 'Compression Ratio vs. RGB PSNR', ...
            'FontWeight', 'bold', 'FontSize', 11, 'Color', [0.1 0.1 0.1]);
        lg1 = legend(target_ax_psnr, 'Location', 'southwest', 'FontSize', 8.5, 'Interpreter', 'none');
        lg1.TextColor = [0.1 0.1 0.1];
        target_ax_psnr.GridAlpha = 0.25;
        hold(target_ax_psnr, 'off');

        % --- Bottom Plot: CR vs. RGB SSIM ---
        cla(target_ax_ssim);
        hold(target_ax_ssim, 'on');
        grid(target_ax_ssim, 'on');
        box(target_ax_ssim, 'on');

        for ii = 1:numel(state.default_names)
            mask = state.default_tbl.Image == string(state.default_names{ii});
            sub = state.default_tbl(mask, :);
            plot(target_ax_ssim, sub.Byte_CR, sub.RGB_SSIM, state.default_markers{ii}, ...
                'Color', state.default_colors(ii, :), ...
                'LineWidth', 1.8, 'MarkerSize', 6, ...
                'MarkerFaceColor', state.default_colors(ii, :), ...
                'DisplayName', state.default_labels{ii});
        end

        for cc = 1:numel(state.custom_curves)
            cv = state.custom_curves(cc);
            plot(target_ax_ssim, cv.cr, cv.ssim, cv.marker, ...
                'Color', cv.color, 'LineWidth', 2.2, 'MarkerSize', 7, ...
                'MarkerFaceColor', cv.color, 'DisplayName', cv.label);
        end

        if ~isempty(state.active_point)
            ap = state.active_point;
            plot(target_ax_ssim, ap.cr, ap.ssim, 'p', ...
                'MarkerSize', 12, 'MarkerEdgeColor', [0 0 0], ...
                'MarkerFaceColor', [1.00 0.82 0.10], 'LineWidth', 1.2, ...
                'DisplayName', ap.label);
        end

        xlabel(target_ax_ssim, 'Byte-Based Compression Ratio (CR, Compact 8x8 Block Packets)', ...
            'FontWeight', 'bold', 'FontSize', 10, 'Color', [0.1 0.1 0.1]);
        ylabel(target_ax_ssim, 'End-to-End RGB SSIM', ...
            'FontWeight', 'bold', 'FontSize', 10, 'Color', [0.1 0.1 0.1]);
        title(target_ax_ssim, 'Compression Ratio vs. RGB SSIM', ...
            'FontWeight', 'bold', 'FontSize', 11, 'Color', [0.1 0.1 0.1]);
        lg2 = legend(target_ax_ssim, 'Location', 'southwest', 'FontSize', 8.5, 'Interpreter', 'none');
        lg2.TextColor = [0.1 0.1 0.1];
        target_ax_ssim.GridAlpha = 0.25;
        hold(target_ax_ssim, 'off');
    end

    function out_folder = exportFiveOutputs(img_name, img_rgb_proc, Y, Cb_sub, Cr_sub, Y_dct, Y_q, res, rec_rgb, ssim_map)
        clean_base = sanitizeFolderName(img_name);
        out_folder = fullfile(state.script_dir, 'outputs', clean_base);
        if ~exist(out_folder, 'dir')
            mkdir(out_folder);
        end

        % 1. stage1_ycbcr_subsampling.png
        f1 = createHiddenExportFig([80 80 920 660]);
        c1 = onCleanup(@() closeIfValid(f1)); %#ok<NASGU>
        subplot(2,2,1); imshow(img_rgb_proc); title('Original RGB', 'Color', 'k', 'FontWeight', 'bold');
        subplot(2,2,2); imshow(Y);            title('Y Channel (Luminance - Full Resolution)', 'Color', 'k', 'FontWeight', 'bold');
        subplot(2,2,3); imshow(Cb_sub);       title('Cb Channel (Blue Difference - Subsampled)', 'Color', 'k', 'FontWeight', 'bold');
        subplot(2,2,4); imshow(Cr_sub);       title('Cr Channel (Red Difference - Subsampled)', 'Color', 'k', 'FontWeight', 'bold');
        exportgraphics(f1, fullfile(out_folder, 'stage1_ycbcr_subsampling.png'), 'Resolution', 300, 'BackgroundColor', 'white');
        close(f1);

        % 2. stage1_manual_2d_dct.png
        f2 = createHiddenExportFig([80 80 960 400]);
        c2 = onCleanup(@() closeIfValid(f2)); %#ok<NASGU>
        ph = min(64, size(Y, 1)); pw = min(64, size(Y, 2));
        subplot(1,2,1); imshow(Y(1:ph, 1:pw));
        title('Spatial Domain (Pixels)', 'Color', 'k', 'FontWeight', 'bold');
        subplot(1,2,2); imshow(log(abs(Y_dct(1:ph, 1:pw)) + 1), []);
        colormap(gca, jet); cb = colorbar; cb.Color = 'k';
        title('Frequency Domain (Manual 2D-DCT)', 'Color', 'k', 'FontWeight', 'bold');
        exportgraphics(f2, fullfile(out_folder, 'stage1_manual_2d_dct.png'), 'Resolution', 300, 'BackgroundColor', 'white');
        close(f2);

        % 3. stage1_quantization_effect.png
        f3 = createHiddenExportFig([80 80 960 400]);
        c3 = onCleanup(@() closeIfValid(f3)); %#ok<NASGU>
        subplot(1,2,1); imshow(log(abs(Y_dct(1:8, 1:8)) + 1), []);
        colormap(gca, jet); cb1 = colorbar; cb1.Color = 'k';
        title('Before Quantization (DCT Coefficients)', 'Color', 'k', 'FontWeight', 'bold');
        subplot(1,2,2); imshow(log(abs(Y_q(1:8, 1:8)) + 1), []);
        colormap(gca, jet); cb2 = colorbar; cb2.Color = 'k';
        title(sprintf('After Quantization (Q = %.2f)', res.optimal_Q), 'Color', 'k', 'FontWeight', 'bold');
        exportgraphics(f3, fullfile(out_folder, 'stage1_quantization_effect.png'), 'Resolution', 300, 'BackgroundColor', 'white');
        close(f3);

        % 4. stage3_<clean_base>_psnr_ssim.png
        f4 = createHiddenExportFig([80 80 1120 360]);
        c4 = onCleanup(@() closeIfValid(f4)); %#ok<NASGU>
        subplot(1,3,1); imshow(im2uint8(img_rgb_proc));
        title(sprintf('Original %s (%dx%d)', img_name, size(img_rgb_proc,1), size(img_rgb_proc,2)), ...
            'Color', 'k', 'FontWeight', 'bold', 'Interpreter', 'none');
        subplot(1,3,2); imshow(im2uint8(rec_rgb));
        title(sprintf('Reconstructed (Q=%.2f, CR=%.2fx)\nPSNR: %.2f dB | SSIM: %.4f', ...
            res.optimal_Q, res.byte_cr, res.rgb_psnr, res.rgb_ssim), 'Color', 'k', 'FontWeight', 'bold');
        subplot(1,3,3); imshow(mean(ssim_map, 3), [0.5 1]);
        colormap(gca, turbo); cb3 = colorbar; cb3.Color = 'k';
        title(sprintf('Local SSIM Map\n(Mean SSIM: %.4f)', res.rgb_ssim), 'Color', 'k', 'FontWeight', 'bold');
        exportgraphics(f4, fullfile(out_folder, sprintf('stage3_%s_psnr_ssim.png', clean_base)), ...
            'Resolution', 300, 'BackgroundColor', 'white');
        close(f4);

        % 5. multi_image_rate_distortion.png (Default 3 + Custom curves + Active point)
        f5 = createHiddenExportFig([100 100 1080 440]);
        c5 = onCleanup(@() closeIfValid(f5)); %#ok<NASGU>
        ex_ax1 = subplot(1,2,1);
        ex_ax2 = subplot(1,2,2);
        renderRateDistortionPlots(ex_ax1, ex_ax2);
        set(ex_ax1, 'XColor', 'k', 'YColor', 'k', 'FontName', 'Calibri');
        set(ex_ax2, 'XColor', 'k', 'YColor', 'k', 'FontName', 'Calibri');
        exportgraphics(f5, fullfile(out_folder, 'multi_image_rate_distortion.png'), ...
            'Resolution', 300, 'BackgroundColor', 'white');
        close(f5);
    end
end

%% ==================== STANDALONE HELPER FUNCTIONS ====================

function [results, final_rgb, ssim_map, Y_q] = runFromDct(image_path, Y, Cb_sub, Cr_sub, Y_dct, Cb_dct, Cr_dct, orig_r, orig_c, param_val, mode_str, start_Q)
% Runs quantization -> 8x8 packet framing -> binary export -> receiver decode -> metrics
if nargin < 12 || isempty(start_Q)
    start_Q = 0.2;
end
orig_rgb = [];
if strcmp(mode_str, 'rgb')
    orig_rgb = readRgbSafe(image_path);   % end-to-end RGB target needs the original pixels
end
[Y_q, Cb_q, Cr_q, opt_Q, y_psnr] = quantize_and_optimize(Y, Cb_sub, Cr_sub, Y_dct, Cb_dct, Cr_dct, param_val, false, mode_str, start_Q, orig_rgb);
[bitstream, pkt_info]            = rle_encode(Y_q, Cb_q, Cr_q, orig_r, orig_c, opt_Q);

tmp_bin = [tempname, '_p14.bin'];
c_tmp = onCleanup(@() deleteIfExists(tmp_bin)); %#ok<NASGU>
export_payload(bitstream, tmp_bin);

[Y_seq, Cb_seq, Cr_seq, pad_r, pad_c, opt_Q_rx, rx_stats] = decode_rle(tmp_bin);
[Y_q_rec, Cb_q_rec, Cr_q_rec]                             = inverse_zigzag(Y_seq, Cb_seq, Cr_seq, pad_r, pad_c);
exact_match = isequal(Y_q, Y_q_rec) && isequal(Cb_q, Cb_q_rec) && isequal(Cr_q, Cr_q_rec);
[Y_rec, Cb_rec, Cr_rec]                                   = apply_inverse_dct(Y_q_rec, Cb_q_rec, Cr_q_rec, opt_Q_rx);
final_rgb                                                 = reconstruct_image(Y_rec, Cb_rec, Cr_rec, orig_r, orig_c);
[mse_val, psnr_val, ssim_val, ssim_map]                   = analyze_performance(image_path, final_rgb, false);

if strcmp(mode_str, 'psnr')
    target_y_val = param_val;
else
    target_y_val = NaN;
end

results = struct( ...
    'image', image_path, ...
    'mode', mode_str, ...
    'processed_size', [pad_r, pad_c], ...
    'target_y_psnr', target_y_val, ...
    'optimal_Q', opt_Q, ...
    'achieved_y_psnr', y_psnr, ...
    'total_packets', pkt_info.total_packets, ...
    'file_bytes', rx_stats.file_bytes, ...
    'overhead_pct', pkt_info.overhead_pct, ...
    'byte_cr', pkt_info.byte_cr, ...
    'exact_decode_match', exact_match, ...
    'rgb_mse', mse_val, ...
    'rgb_psnr', psnr_val, ...
    'rgb_ssim', ssim_val);
end

function v_norm = normalize01(v)
vmin = min(v);
vmax = max(v);
if vmax - vmin < eps
    v_norm = ones(size(v));
else
    v_norm = (v - vmin) / (vmax - vmin);
end
end

function img_rgb = readRgbSafe(image_path)
[img_raw, cmap] = imread(image_path);
if ~isempty(cmap)
    img_raw = ind2rgb(img_raw, cmap);
elseif size(img_raw, 3) == 1
    img_raw = repmat(img_raw, 1, 1, 3);
elseif size(img_raw, 3) > 3
    img_raw = img_raw(:, :, 1:3);
end
img_rgb = im2double(img_raw);
end

function clean_name = sanitizeFolderName(filename)
[~, base, ~] = fileparts(char(filename));
clean_name = regexprep(base, '[^a-zA-Z0-9_-]', '_');
if isempty(clean_name)
    clean_name = 'custom_image';
end
end

function f = createHiddenExportFig(pos)
f = figure('Visible', 'off', 'Color', 'w', 'Position', pos);
try theme(f, 'light'); catch, end
end

function closeIfValid(h)
if ~isempty(h) && isvalid(h)
    close(h);
end
end

function deleteIfExists(fpath)
if exist(fpath, 'file')
    delete(fpath);
end
end
