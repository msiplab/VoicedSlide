function out = writeVideo(f, clips, cfg, progress, subs)
% WRITEVIDEO  clips から音声付き MP4 を書き出す (ポインタの描き込み・字幕トラックにも対応)
%
%   out = vs.writeVideo("out/presentation.mp4", clips, cfg)
%   out = vs.writeVideo(..., @(k, n) ...)   % 進捗コールバック
%   out = vs.writeVideo(..., progress, struct(file=["a_ja.srt","a_en.srt"], lang=["ja","en"]))
%         % SRT を字幕トラック (mov_text) として入れる。再生ソフトで切り替えられる
%
%   映像は、変わり目の画像 (スライド 1 枚・ポインタのあるフレーム。どれも JPEG) だけを画像に書き、表示する
%   フレーム数と一緒に ffmpeg の concat に渡して H.264 にする。全体の音声は WAV にまとめて多重化する。
%   ffmpeg が見つからない場合は、VideoWriter で音声なしの動画を書き、全体の WAV を残して警告する。
%   cfg.pointerMode が "off" 以外で cfg.pointerOutput が "mp4" か "both" のとき、
%   clips(k).pointer のポインタを描き込む。BGM・効果音の設定があれば声に重ねる (vs.soundLayers)。
%   out は最終的にできた動画ファイルのパス。

arguments
    f, clips, cfg
    progress = []
    subs = struct(file=strings(1, 0), lang=strings(1, 0))
end

[folder, name] = fileparts(f);
fullWav = fullfile(folder, name + ".wav");
usePointer = cfg.pointerMode ~= "off" && ismember(cfg.pointerOutput, ["mp4", "both"]);
[hasFfmpeg, ~] = system(sprintf('"%s" -version', cfg.ffmpeg));
hasFfmpeg = hasFfmpeg == 0;

% --- 映像 ---
if hasFfmpeg
    % 変わり目の画像 (スライド 1 枚とポインタのあるフレーム) だけを書き、表示するフレーム数と一緒に
    % ffmpeg の concat に渡す。止まっている区間をフレームごとに書かないので速い
    frameDir = fullfile(folder, name + "_frames");
    if isfolder(frameDir), rmdir(frameDir, "s"); end
    mkdir(frameDir);
    cleanFrames = onCleanup(@() rmdir(frameDir, "s"));
    [files, counts] = keyFrames(clips, cfg, usePointer, frameDir, progress);
    % 注意: ffmpeg 4.4 の concat は画像の時刻を 1/25 秒刻みで持つので、境目が 1 フレーム (33 ms) 前後する
    % ことがある (たまらない。番号の画像で 1.2% のフレーム)
    videoIn = fullfile(frameDir, "frames.ffconcat");
    writeConcat(videoIn, files, counts, cfg.fps);
    videoArgs = sprintf('-f concat -safe 0 -i "%s"', videoIn);
    % fps フィルターで一定のフレームレートにしてから、concat の最後に繰り返した画像のぶんを trim で切る
    % (-frames:v だと出力ごと閉じて音声が切れた。-r は trim の後に効くので数がずれる)
    % 色の形式 (yuv420p) は fps の前に変える (増やしたフレームごとに変換しないように)
    % エンコードは CPU (libx264)。NVIDIA の GPU (h264_nvenc) も試したが、止まった画面が続くので速くならなかった
    % (13 分の動画で libx264 42.9 秒 / NVENC p4 63.7 秒・p1 41.3 秒)
    vcodec = sprintf('-vf "format=yuv420p,fps=%d,trim=end_frame=%d" -c:v libx264 -preset veryfast -tune stillimage -crf %d -pix_fmt yuv420p', ...
        cfg.fps, sum(counts), optField(cfg, "videoCrf", 18));
else
    files = strings(0, 1);
    silentMp4 = writeFrames(clips, cfg, usePointer, folder, name, progress);   % ffmpeg がなければ VideoWriter で
end

% --- 音声 (全スライドを連結) ---
y = cell(numel(clips), 1);
for k = 1:numel(clips)
    [y{k}, fs] = audioread(clips(k).wav);
end
y = vertcat(y{:});
if vs.soundLayers(cfg, clips), y = vs.soundLayers(clips, cfg, y); end   % BGM と効果音を重ねる
audiowrite(fullWav, y, fs, BitsPerSample=16);

% --- 多重化 (映像 + 音声 + 字幕トラック) ---
iso = struct(ja="jpn", en="eng");
title = struct(ja="Japanese", en="English");   % system() に日本語を渡すと文字化けするため英語にする
inputs = ""; maps = ""; meta = "";
subs.file = string(subs.file); subs.lang = string(subs.lang);
for i = 1:numel(subs.file)
    inputs = inputs + sprintf(' -i "%s"', subs.file(i));
    maps = maps + sprintf(' -map %d:s', i + 1);
    meta = meta + sprintf(' -metadata:s:s:%d language=%s -metadata:s:s:%d title="%s"', ...
        i - 1, iso.(subs.lang(i)), i - 1, title.(subs.lang(i)));
end
subOpts = "";
if numel(subs.file) > 0, subOpts = " -c:s mov_text" + meta; end
% -shortest は付けない (字幕ストリームは最後の字幕で終わるため、末尾の無音が切れてしまう)。
% 映像と音声はフレーム境界にそろえてあり、同じ長さになっている。
if ~hasFfmpeg
    warning("vs:ffmpeg", vs.tr("ffmpeg が見つからないので、音声なしの動画と WAV を残します (%s)。"), cfg.ffmpeg);
    out = string(silentMp4);
    return
end
cmd = sprintf('"%s" -y -loglevel error %s -i "%s"%s -map 0:v -map 1:a%s %s -c:a aac -b:a %dk%s "%s"', ...
    cfg.ffmpeg, videoArgs, fullWav, inputs, maps, vcodec, optField(cfg, "audioBitrate", 192), subOpts, f);
[st, msg] = system(cmd);
if st ~= 0 && hasFfmpeg && ~isempty(files)
    % libx264 のない ffmpeg などで失敗したら、VideoWriter で全部のフレームを書いて多重化だけ ffmpeg で行う
    warning("vs:ffmpegEncode", vs.tr("ffmpeg での映像の書き出しに失敗したので、VideoWriter で書き直します:\n%s"), msg);
    silentMp4 = writeFrames(clips, cfg, usePointer, folder, name, progress);
    vcodec = "-c:v copy";
    if endsWith(silentMp4, ".avi"), vcodec = "-c:v mpeg4 -q:v 2"; end
    cmd = sprintf('"%s" -y -loglevel error -i "%s" -i "%s"%s -map 0:v -map 1:a%s %s -c:a aac -b:a %dk%s "%s"', ...
        cfg.ffmpeg, silentMp4, fullWav, inputs, maps, vcodec, optField(cfg, "audioBitrate", 192), subOpts, f);
    [st, msg] = system(cmd);
    if st == 0, delete(silentMp4); end
end
if st ~= 0
    error("vs:ffmpeg", vs.tr("ffmpeg で動画を書き出せませんでした:\n%s"), msg);
end
out = string(f);
end

function [files, counts] = keyFrames(clips, cfg, usePointer, frameDir, progress)
% 変わり目の画像 (スライドもポインタのあるフレームも JPEG 品質 98。形式をそろえる) を書き、それぞれを何フレーム表示するかを返す (続く同じ画像はまとめる)
files = strings(0, 1); counts = zeros(0, 1);
badge = vs.badgeClips(clips, cfg);
for k = 1:numel(clips)
    if ~isempty(progress), progress(k, numel(clips)); end
    c = clips(k);
    src = imread(c.img);
    img = slc.fitImage(src, cfg.width, cfg.height);
    if badge(k), img = vs.synthBadge(img, cfg, vs.slideSize(c, src)); end   % 合成音声の印 (黒帯があれば帯の中に。ポインタはこの上に描く)
    % スライドの画像もポインタのコマと同じ JPEG (品質 98) にする。ffmpeg 4.4 の concat は最初のファイルの形式で全部を読むので、
    % PNG と JPEG が混ざると JPEG (ポインタのコマ) が「Invalid PNG signature」で捨てられ、動画にポインタが 1 コマも出なかった (1.11.5)
    still = fullfile(frameDir, sprintf("s%03d.jpg", k));
    imwrite(img, still, Quality=98);
    if usePointer && ~isempty(c.pointer)
        P = vs.pointerTrack(c.pointer, c.dur, cfg.fps);
        Q = vs.toPixels(P, c.cb);
    else
        P = zeros(c.dur, 3);
    end
    lastKey = []; nPtr = 0;
    for fr = 1:c.dur
        if P(fr, 3) > 0
            key = [Q(fr, :), P(fr, 3)];          % 止まっている間は同じ画像
        else
            key = [];
        end
        if fr > 1 && isequal(key, lastKey)
            counts(end) = counts(end) + 1;
            continue
        end
        if isempty(key)
            file = still;
        else
            nPtr = nPtr + 1;
            % ポインタのある画像は数が多いので JPEG (品質 98) にする。PNG の 1/8 の時間で、H.264 にした後の
            % 画質は同じ (PSNR 40.7 dB。H.264 の劣化のほうが大きい)
            file = fullfile(frameDir, sprintf("s%03d_p%04d.jpg", k, nPtr));
            st = struct(px=Q(fr, 1), py=Q(fr, 2), a=P(fr, 3), box=Q(fr, 3:6));
            imwrite(vs.drawPointerShape(img, st, cfg), file, Quality=98);
        end
        files(end+1, 1) = file; counts(end+1, 1) = 1; %#ok<AGROW>
        lastKey = key;
    end
end
end

function writeConcat(file, files, counts, fps)
% ffmpeg の concat の一覧。duration はフレーム数 / fps。最後の画像は duration が効かないので、もう一度書く
q = @(p) "file '" + replace(replace(string(p), "\", "/"), "'", "'\''") + "'";
lines = strings(2 * numel(files) + 2, 1);
lines(1) = "ffconcat version 1.0";
for i = 1:numel(files)
    lines(2 * i) = q(files(i));
    lines(2 * i + 1) = sprintf("duration %.6f", counts(i) / fps);
end
lines(end) = q(files(end));
writelines(lines, file);
end

function silentMp4 = writeFrames(clips, cfg, usePointer, folder, name, progress)
% ffmpeg がないとき: VideoWriter で全部のフレームを書く (音声なし)
profile = "MPEG-4"; ext = ".mp4";
if ~any(string({VideoWriter.getProfiles().Name}) == "MPEG-4")
    profile = "Motion JPEG AVI"; ext = ".avi";      % Linux の VideoWriter は MPEG-4 を書けない
end
silentMp4 = fullfile(folder, name + "_video" + ext);
vw = VideoWriter(silentMp4, profile);
vw.FrameRate = cfg.fps;
vw.Quality = 95;
open(vw);
cleanVw = onCleanup(@() close(vw));
chunk = cfg.fps;                               % ポインタのない区間は 1 秒分ずつ書き込む
badge = vs.badgeClips(clips, cfg);
for k = 1:numel(clips)
    if ~isempty(progress), progress(k, numel(clips)); end
    c = clips(k);
    src = imread(c.img);
    img = slc.fitImage(src, cfg.width, cfg.height);
    if badge(k), img = vs.synthBadge(img, cfg, vs.slideSize(c, src)); end   % 合成音声の印 (黒帯があれば帯の中に。ポインタはこの上に描く)
    if usePointer && ~isempty(c.pointer)
        P = vs.pointerTrack(c.pointer, c.dur, cfg.fps);
        Q = vs.toPixels(P, c.cb);                % ページ比率 → 画素
    else
        P = zeros(c.dur, 3);
    end
    block = repmat(img, 1, 1, 1, chunk);
    lastKey = []; lastFrame = [];
    fr = 1;
    while fr <= c.dur
        if P(fr, 3) > 0
            key = [Q(fr, :), P(fr, 3)];            % 止まっている間は前のフレームを使い回す
            if ~isequal(key, lastKey)
                st = struct(px=Q(fr, 1), py=Q(fr, 2), a=P(fr, 3), box=Q(fr, 3:6));
                lastFrame = vs.drawPointerShape(img, st, cfg);
                lastKey = key;
            end
            writeVideo(vw, lastFrame);
            fr = fr + 1;
        else
            last = find(P(fr:end, 3) > 0, 1) + fr - 2;      % ポインタのない区間の最後
            if isempty(last), last = c.dur; end
            m = min(last - fr + 1, chunk);
            writeVideo(vw, block(:, :, :, 1:m));
            fr = fr + m;
        end
    end
end
end

function v = optField(cfg, name, default)
% 設定に無ければ既定値 (古い project.json でも動くように)
if isfield(cfg, name) && ~isempty(cfg.(name)), v = cfg.(name); else, v = default; end
end
