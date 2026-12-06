function out = writeHtml(f, clips, cfg, opts)
% WRITEHTML  clips から 1 ファイルの HTML を書き出す (ブラウザで開くと、声に合わせてスライドが進む)
%
%   out = vs.writeHtml("out/presentation.html", clips, cfg)
%   out = vs.writeHtml(..., Title="VoicedSlide 入門")
%
%   MP4 と同じ材料
%   (スライドの絵に合成音声の印、スライドごとの声、ポインタ、字幕) を 1 つの HTML に入れる。ページは resources/player.html
%   (VoicedSlide 専用の小さな再生ページ: 再生・一時停止、前後のスライド、シークバー、字幕の言語、キー操作)。
%   - 絵: MP4 と同じ (slc.fitImage + 合成音声の印) を JPEG (cfg.htmlJpegQuality) で
%   - 声: スライドごとの WAV を MP3 (ffmpeg、cfg.htmlMp3Kbps) で。ffmpeg が無ければ 16 kHz の WAV (大きくなる)
%   - ポインタ: vs.pointerTrack (MP4 と同じ計算) を 0.1 秒ごとに、画面に対する比率で
%   - 字幕: cfg.subLangs の言語ごとに、SRT (vs.writeSrt) と同じ割り当て (発話区間を文字数の比で)
%   ページはネットワークに何も送らず、外のファイルも読まない (すべてこのファイルの中)。

arguments
    f (1, 1) string
    clips struct
    cfg struct
    opts.Title (1, 1) string = ""
end
title = opts.Title;
if strlength(title) == 0, [~, title] = fileparts(cfg.pdfFile); end
if strlength(title) == 0, title = "VoicedSlide"; end
q = 85; if isfield(cfg, "htmlJpegQuality"), q = cfg.htmlJpegQuality; end
kbps = 64; if isfield(cfg, "htmlMp3Kbps"), kbps = cfg.htmlMp3Kbps; end
ff = "ffmpeg"; if isfield(cfg, "ffmpeg") && strlength(cfg.ffmpeg) > 0, ff = string(cfg.ffmpeg); end
[st, ~] = system(sprintf('"%s" -version', ff)); hasFf = st == 0;
usePointer = cfg.pointerMode ~= "off" && ismember(cfg.pointerOutput, ["mp4", "both"]);
langs = strtrim(split(string(cfg.subLangs), ","))'; langs = langs(ismember(langs, ["ja", "en"]));
tmp = tempname; mkdir(tmp); cl = onCleanup(@() rmdir(tmp, "s"));
badge = vs.badgeClips(clips, cfg);
slides = cell(numel(clips), 1);
for k = 1:numel(clips)
    c = clips(k);
    src = imread(c.img);
    img = slc.fitImage(src, cfg.width, cfg.height);
    if badge(k), img = vs.synthBadge(img, cfg, vs.slideSize(c, src)); end
    jf = fullfile(tmp, sprintf("s%03d.jpg", k));
    imwrite(img, jf, Quality=q);
    s = struct(img="data:image/jpeg;base64," + b64(jf), audio="", dur=c.dur / cfg.fps, start=c.start / cfg.fps, ptr={zeros(0, 7)}, subs=struct());
    % 声
    if strlength(c.wav) > 0 && isfile(c.wav)
        if hasFf
            mf = fullfile(tmp, sprintf("a%03d.mp3", k));
            [st2, ~] = system(sprintf('"%s" -v error -y -i "%s" -ac 1 -b:a %dk "%s"', ff, c.wav, kbps, mf));
            if st2 == 0, s.audio = "data:audio/mpeg;base64," + b64(mf); end
        end
        if strlength(s.audio) == 0
            [y, fs] = audioread(c.wav); y = resample(mean(y, 2), 16000, fs);
            wf = fullfile(tmp, sprintf("a%03d.wav", k)); audiowrite(wf, y, 16000);
            s.audio = "data:audio/wav;base64," + b64(wf);
        end
    end
    % ポインタ (0.1 秒ごと、画面に対する比率)
    if usePointer && ~isempty(c.pointer)
        P = vs.pointerTrack(c.pointer, c.dur, cfg.fps);
        Q = vs.toPixels(P, c.cb);
        idx = unique(min(c.dur, max(1, round((0:0.1:c.dur / cfg.fps) * cfg.fps) + 1)));
        R = [Q(idx, 1) / cfg.width, Q(idx, 2) / cfg.height, P(idx, 3), Q(idx, 3) / cfg.width, Q(idx, 4) / cfg.height, Q(idx, 5) / cfg.width, Q(idx, 6) / cfg.height];
        if ~any(R(:, 3) > 0), R = zeros(0, 7); end
        s.ptr = round(R, 4);                         % N×7 → JSON の行の配列
    end
    % 字幕 (スライドの先頭からの秒)
    for lang = langs
        s.subs.(lang) = cues(c, lang, cfg);          % {{開始, 終了, 文}, …}
    end
    slides{k} = s;
end
data = struct(title=title, lang=string(audioLang(cfg)), width=cfg.width, height=cfg.height, subLangs={cellstr(langs)}, ...
    pointer=struct(shape=string(cfg.pointerShape), color=cssColor(vs.pointerColor(cfg.pointerColor)), size=100 * cfg.pointerSize / cfg.width), ...
    slides={slides});
page = string(fileread(fullfile(vs.appRoot(), "resources", "player.html"), Encoding="UTF-8"));
json = replace(jsonencode(data), "</", "<\/");             % </script> を閉じさせない
page = replace(page, "__TITLE__", htmlEscape(title));
page = replace(page, "__DATA__", json);
fid = fopen(f, "w", "n", "UTF-8");
if fid < 0, error("vs:writeHtml", vs.tr("ファイルを書き込めません: %s"), f); end
fwrite(fid, unicode2native(page, "UTF-8")); fclose(fid);
out = f;
end

function L = cues(c, lang, cfg)
% 1 枚の字幕: {[開始 終了 文]} (vs.writeSrt と同じ割り当て。秒はスライドの先頭から)
L = {};
if isempty(c.speech), return; end
t = string(c.texts.(lang));
if strlength(t) == 0 && lang == string(audioLang(cfg)), t = c.text; end
if strlength(t) == 0, return; end
maxChars = cfg.srtMaxChars; if lang == "en", maxChars = cfg.srtMaxCharsEn; end
parts = vs.splitSubtitle(t, maxChars, lang);
if isempty(parts), return; end
w = strlength(parts) / sum(strlength(parts));
t0 = c.speech(1) - c.start / cfg.fps; T = diff(c.speech);
for p = 1:numel(parts)
    t1 = t0 + w(p) * T;
    L{end+1} = {round(t0, 2), round(t1, 2), char(parts(p))}; %#ok<AGROW>
    t0 = t1;
end
end

function v = audioLang(cfg)
% 音声の言語 (ページの案内の言語)
v = "ja"; if isfield(cfg, "audioLang") && strlength(cfg.audioLang) > 0, v = string(cfg.audioLang); end
end

function s = b64(file)
fid = fopen(file, "r"); b = fread(fid, Inf, "*uint8"); fclose(fid);
s = string(matlab.net.base64encode(b));
end

function s = cssColor(rgb)
s = sprintf("rgba(%d,%d,%d,0.9)", round(255 * rgb));
end

function s = htmlEscape(t)
s = replace(replace(replace(string(t), "&", "&amp;"), "<", "&lt;"), ">", "&gt;");
end
