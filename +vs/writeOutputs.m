function [files, msgs] = writeOutputs(clips, cfg, what, progress)
% WRITEOUTPUTS  タイムライン (clips) から XML・字幕・MP4 を書き出す
%
%   [files, msgs] = vs.writeOutputs(clips, cfg, "xml")     % XML と字幕 (SRT)
%   [files, msgs] = vs.writeOutputs(clips, cfg, "video")   % 字幕 (SRT) と MP4 (cfg.htmlOutput なら 1 ファイルの HTML も)
%   [files, msgs] = vs.writeOutputs(clips, cfg, "all")
%
%   字幕は cfg.subLangs ("ja" / "en" / "ja,en" / "none") の言語ごとに
%   presentation_<言語>.srt を書く (Premiere Pro で読み込む)。
%   cfg.subTrack が true なら、MP4 にも字幕トラックとして入れる。
%   msgs は注意 (その言語のセリフがないスライドなど)。files は書き出したファイル。

arguments
    clips, cfg
    what string = "all"
    progress = []
end

files = strings(0, 1); msgs = strings(0, 1);
out = cfg.outDir;
if ~isfolder(out), mkdir(out); end

% --- 字幕 ---
langs = strtrim(split(string(cfg.subLangs), ","))';
langs = langs(ismember(langs, ["ja", "en"]));       % "none" や空欄は字幕なし
subs = struct(file=strings(1, 0), lang=strings(1, 0));
for lang = langs
    f = fullfile(out, "presentation_" + lang + ".srt");
    maxChars = cfg.srtMaxChars;
    if lang == "en", maxChars = cfg.srtMaxCharsEn; end
    nMissing = vs.writeSrt(f, clips, maxChars, lang);
    if nMissing > 0
        msgs(end+1) = sprintf(vs.tr("字幕 (%s): %d 枚のスライドにこの言語のセリフがありません。") + ...
            vs.tr("「自動生成」タブの翻訳で下書きを作れます。"), lang, nMissing); %#ok<AGROW>
    end
    files(end+1) = f; %#ok<AGROW>
    subs.file(end+1) = f; subs.lang(end+1) = lang;
end

% --- Premiere 用 XML ---
if ismember(what, ["xml", "all"])
    ov = [];
    if cfg.pointerMode ~= "off" && ismember(cfg.pointerOutput, ["premiere", "both"])
        ov = vs.pointerOverlays(clips, cfg, fullfile(out, "pointer"));
    end
    snd = struct(bgm="", sfx=struct(wav={}, start={}, dur={}));
    if vs.soundLayers(cfg, clips), snd = soundFiles(clips, cfg, fullfile(out, "sound")); end
    f = fullfile(out, "presentation.xml");
    vs.writeFcpXml(f, clips, cfg, ov, snd);
    files(end+1) = f;
end

% --- MP4 ---
if ismember(what, ["video", "all"])
    if ~cfg.subTrack, subs = struct(file=strings(1, 0), lang=strings(1, 0)); end
    lastwarn("");
    files(end+1) = vs.writeVideo(fullfile(out, "presentation.mp4"), clips, cfg, progress, subs);
    [msg, id] = lastwarn();
    if id == "vs:ffmpeg", msgs(end+1) = msg; end
    if ~isfield(cfg, "htmlOutput") || cfg.htmlOutput                     % 1 ファイルの HTML (ブラウザで開く。1.12.0)
        files(end+1) = vs.writeHtml(fullfile(out, "presentation.html"), clips, cfg, Title=string(optTitle(cfg)));
    end
end
end

function snd = soundFiles(clips, cfg, dir)
% Premiere 用: BGM (ダッキングとフェードをかけた全体の長さ) を bgm.wav に、効果音は音ごとに sfx_<名前>.wav に書く
if isfolder(dir), delete(fullfile(dir, "*.wav")); else, mkdir(dir); end
fs = clips(1).fs;
[~, bgm, ~, ev] = vs.soundLayers(clips, cfg);
snd = struct(bgm="", sfx=struct(wav={}, start={}, dur={}));
if strlength(cfg.bgmFile) > 0
    snd.bgm = string(fullfile(dir, "bgm.wav"));
    audiowrite(snd.bgm, bgm, fs, BitsPerSample=16);
end
for i = 1:numel(ev)
    wav = string(fullfile(dir, "sfx_" + ev(i).name + ".wav"));
    if ~isfile(wav)
        y = slc.soundEffect(ev(i).name, fs, Dir=cfg.sfxDir, Ffmpeg=cfg.ffmpeg) * 10 ^ (cfg.sfxLevel / 20);
        spf = fs / cfg.fps;
        y(end + 1:ceil(numel(y) / spf) * spf, 1) = 0;           % フレームの境まで無音で埋める
        audiowrite(wav, y, fs, BitsPerSample=16);
    end
    info = audioinfo(wav);
    snd.sfx(end + 1) = struct(wav=wav, start=ev(i).frame, dur=round(info.TotalSamples / fs * cfg.fps));
end
end

function t = optTitle(cfg)
t = ""; if isfield(cfg, "htmlTitle"), t = string(cfg.htmlTitle); end
end
