function [scenes, msg] = videoSlides(video, ctx, cfg, cacheDir)
% VIDEOSLIDES  講義の録画 (画面共有) から、いつどのスライドが映っていたかを求める
%
%   [scenes, msg] = vs.videoSlides("video123.mp4", ctx, cfg, "out/video")
%
%   scenes : table (start, end, slide, score)。画面が変わらない場面ごと (秒)。slide = いちばん近いスライド
%            (score はスライドの特徴的な語が映っていた量。cfg.recVideoMinScore 未満なら slide = 0 = 分からない)
%   1. 2 秒ごとのフレーム (ffmpeg、なければ VideoReader) を小さくして、明るく変化の多い範囲を共有画面とみなす (参加者の映像の帯を除く)
%   2. 共有画面が変わったところで場面に分ける (6 秒以上続く場面だけ)
%   3. 場面の真ん中のフレームの共有画面を OCR で読み、スライドの文字 (ctx) と語の重なり (idf) で比べる
%   録画の画面は見せずに PC の中で処理する (学生の顔や名前が映っていることがあるため)。
%   結果は cacheDir に、録画の更新日時とスライドの文字で覚えておく。Computer Vision Toolbox の ocr を使う。

arguments
    video string
    ctx struct
    cfg struct
    cacheDir string
end
msg = "";
n = numel(ctx.imgs);
st = strings(n, 1);
for k = 1:n
    [t, b] = slc.slideText(ctx, k);
    st(k) = join([t; b(:)], " ");
end
if ~isfolder(cacheDir), mkdir(cacheDir); end
[~, stem] = fileparts(video);
cache = fullfile(cacheDir, stem + "_scenes.mat");
key = struct(video=video, time=dir(video).datenum, slides=st);
if isfile(cache)
    c = load(cache);
    if isequal(c.key, key), scenes = c.scenes; return; end
end

% 1. 小さなフレーム (2 秒ごと)。ffmpeg がなければ VideoReader で読む (Windows・macOS)
tmp = string(tempname); c1 = onCleanup(@() deleteIfExists(tmp));
w = 192; h = 108;
[s, ~] = system(sprintf('"%s" -version', cfg.ffmpeg));
useFfmpeg = s == 0;
if useFfmpeg
    [s, out] = system(sprintf('"%s" -v error -y -i "%s" -vf "fps=0.5,scale=%d:%d,format=gray" -f rawvideo "%s"', cfg.ffmpeg, video, w, h, tmp));
    if s ~= 0, error("vs:video", vs.tr("録画を読めませんでした (ffmpeg):\n%s"), out); end
    fid = fopen(tmp); X = fread(fid, Inf, "uint8=>uint8"); fclose(fid);
    X = permute(reshape(X, w, h, []), [2 1 3]);
else
    vr = VideoReader(video);
    ts = 0:2:vr.Duration - 0.1;
    X = zeros(h, w, numel(ts), "uint8");
    for i = 1:numel(ts)
        vr.CurrentTime = ts(i);
        X(:, :, i) = imresize(im2gray(readFrame(vr)), [h w]);
    end
end
nF = size(X, 3);
M = mean(double(X), 3); Sd = std(double(X), 0, 3);
area = M > 0.35 * 255 | Sd > max(8, 2 * median(Sd(:)));   % 明るい (スライドの白地) か、よく変わる所
cols = find(mean(area, 1) > 0.3); rows = find(mean(area(:, cols), 2) > 0.3);
if numel(cols) < w / 4 || numel(rows) < h / 4, cols = 1:w; rows = 1:h; end
x0 = cols(1); x1 = cols(end); y0 = rows(1); y1 = rows(end);
Cr = double(X(y0:y1, x0:x1, :)) / 255;

% 2. 場面
% 画面の変化: 明るさが 0.15 以上変わった画素の割合 (文字だけが変わるスライドの切り替わりも拾う。圧縮の雑音は拾わない)
dif = squeeze(mean(abs(diff(Cr, 1, 3)) > 0.15, [1 2]));
ch = find(dif > 0.003);
edges = [1; ch + 1; nF + 1];
sc = [edges(1:end-1), edges(2:end) - 1];
sc = sc(sc(:, 2) - sc(:, 1) + 1 >= 3, :);

% 3. OCR とスライドの文字の比較
if useFfmpeg, info = videoInfo(cfg.ffmpeg, video); else, info = struct(w=vr.Width, h=vr.Height); end
sx = info.w / w; sy = info.h / h;
crop = sprintf("crop=%d:%d:%d:%d", round((x1 - x0 + 1) * sx), round((y1 - y0 + 1) * sy), round((x0 - 1) * sx), round((y0 - 1) * sy));
TS = arrayfun(@(t) unique(vs.textTokens(t)), st, UniformOutput=false);
vocab = unique(vertcat(TS{:}));
df = zeros(numel(vocab), 1);
for k = 1:n, df = df + ismember(vocab, TS{k}); end
idf = log((n + 1) ./ (df + 0.5));
Mv = false(numel(vocab), n);
for k = 1:n, Mv(:, k) = ismember(vocab, TS{k}); end
png = tmp + ".png"; c2 = onCleanup(@() deleteIfExists(png));
scenes = table(zeros(0, 1), zeros(0, 1), zeros(0, 1), zeros(0, 1), VariableNames=["start", "end", "slide", "score"]);
for j = 1:size(sc, 1)
    tm = (mean(sc(j, :)) - 1) * 2;
    if useFfmpeg
        system(sprintf('"%s" -v error -y -ss %.2f -i "%s" -frames:v 1 -vf "%s" "%s"', cfg.ffmpeg, tm, video, crop, png));
        if ~isfile(png), continue; end
        I = im2gray(imread(png));
    else
        vr.CurrentTime = min(tm, vr.Duration - 0.1);
        I = im2gray(readFrame(vr));
        I = I(max(1, round((y0 - 1) * sy) + 1):min(end, round(y1 * sy)), max(1, round((x0 - 1) * sx) + 1):min(end, round(x1 * sx)));
    end
    r = ocr(I, Model="japanese");
    txt = regexprep(string(r.Text), '(?<=[^\x00-\x7F])\s+(?=[^\x00-\x7F])', '');   % 日本語の OCR は字の間に空白を入れる
    tok = unique(vs.textTokens(txt));
    in = ismember(vocab, tok);
    sco = sum(Mv(in, :) .* idf(in), 1);
    [b, k] = max(sco);
    scenes(end+1, :) = {(sc(j, 1) - 1) * 2, sc(j, 2) * 2, k, b}; %#ok<AGROW>
end
minScore = 5; if isfield(cfg, "recVideoMinScore"), minScore = cfg.recVideoMinScore; end
scenes.slide(scenes.score < minScore) = 0;
save(cache, "key", "scenes");
msg = sprintf(vs.tr("録画 %s: 場面 %d のうち %d でスライドが分かりました (共有画面 %dx%d 中の %d〜%d, %d〜%d)。"), ...
    stem, height(scenes), nnz(scenes.slide > 0), w, h, x0, x1, y0, y1);
end

function info = videoInfo(ffmpeg, video)
ffprobe = replace(ffmpeg, "ffmpeg", "ffprobe");
[~, o] = system(sprintf('"%s" -v error -select_streams v:0 -show_entries stream=width,height -of csv=p=0 "%s"', ffprobe, video));
v = sscanf(o, "%d,%d");
if numel(v) < 2, error("vs:video", vs.tr("録画の大きさが分かりません: %s"), video); end
info = struct(w=v(1), h=v(2));
end

function deleteIfExists(f)
if isfile(f), delete(f); end
end
