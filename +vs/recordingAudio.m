function [y, words, text] = recordingAudio(G, cfg, cacheDir)
% RECORDINGAUDIO  録音の区間を切り出してつなぎ、1 枚のスライドの音声にする (音声合成の代わり)
%
%   [y, words, text] = vs.recordingAudio(G(G.slide == k, :), cfg, cacheDir)
%
%   G     : vs.readSegments / vs.arrangeSegments の区間 (このスライドの分。上から順につなぐ)
%   y     : cfg.sampleRate のモノラル列ベクトル
%   words : [text 中の文字位置, 秒]。slc.markTime で使う (ポインタの時刻)
%   text  : 区間の文をつないだもの (字幕・ポインタの印の文と同じ並び)
%
%   - 録音は cfg.sampleRate のモノラル WAV にして cacheDir に置き、次からはそれを使う (audioread で読めなければ ffmpeg)
%   - 文字起こしに語ごとの時刻 (Whisper の json) があれば、「えー」などの語を切り取る
%   - 区間ごとに音量をそろえ (話している部分の RMS を -20 dBFS に。上げるのは 12 dB まで)、
%     端を 15 ms でフェードし、区間のあいだに 0.35 秒の間を入れる
%   - 語の時刻は、文字起こしの字幕の区切りの時刻から文字数の比で求める

arguments
    G table
    cfg struct
    cacheDir string
end

fs = cfg.sampleRate;
y = zeros(0, 1); words = zeros(0, 2); text = "";
if height(G) == 0, return; end
if ~isfolder(cacheDir), mkdir(cacheDir); end
gap = zeros(round(0.35 * fs), 1);
sep = ""; if all(char(join(G.text, "")) < 128), sep = " "; end
for i = 1:height(G)
    wav = mediaWav(G.media(i), fs, cfg, cacheDir);
    info = audioinfo(wav);
    a = max(1, floor(G.start(i) * fs) + 1); b = min(info.TotalSamples, ceil(G.end(i) * fs));
    if b <= a, continue; end
    x = audioread(wav, [a b]);
    x = mean(x, 2);
    % 語ごとの時刻があれば言いよどみを切り取る (切り取った区間は、後の時刻の対応にも使う)
    cut = fillerCuts(G.transcript(i), G.start(i), G.end(i));
    keep = true(numel(x), 1);
    for c = 1:size(cut, 1)
        keep(max(1, round((cut(c, 1) - G.start(i)) * fs) + 1):min(numel(x), round((cut(c, 2) - G.start(i)) * fs))) = false;
    end
    if i > 1 && ~(G.media(i) == G.media(i-1) && abs(G.start(i) - G.end(i-1)) < 0.05)
        y = [y; gap]; %#ok<AGROW>               % 続いていない区間のあいだに間を入れる
    end
    t0 = numel(y) / fs;                          % この区間の出力の開始時刻
    srcT = (0:numel(x)-1)' / fs;                 % 区間の先頭からの元の時刻
    outT = (cumsum(keep) - 1) / fs;              % 切り取った後の時刻
    x = x(keep);
    x = vs.levelAudio(x, fs);                   % 音量をそろえ、端をフェードする
    % 語の時刻 (文字位置は、つないだ text の中の位置)
    seg = G.text(i);
    if strlength(text) > 0, text = text + sep; end
    off = strlength(text);
    text = text + seg;
    an = cueAnchors(G.transcript(i), G.start(i), G.end(i), strlength(seg));
    an(end+1, :) = [strlength(seg) + 1, G.end(i)];   %#ok<AGROW> % 区間の終わり
    for k = 1:size(an, 1) - 1                    % 区切りのあいだは文字数の比で 1 文字ずつ時刻を補う
        for p = an(k, 1):max(an(k, 1), an(k+1, 1) - 1)
            ts = an(k, 2) + (p - an(k, 1)) / max(1, an(k+1, 1) - an(k, 1)) * (an(k+1, 2) - an(k, 2));
            [~, j] = min(abs(srcT - (ts - G.start(i))));
            words(end+1, :) = [off + p, t0 + outT(j)]; %#ok<AGROW>
        end
    end
    y = [y; x]; %#ok<AGROW>
end
pk = max(abs(y));
if pk > 0.99, y = y * (0.99 / pk); end
words = sortrows(words, 1);
end

function wav = mediaWav(media, fs, cfg, cacheDir)
% 録音を fs のモノラル WAV にする (名前とサイズ・更新日時で区別して、作り直しを避ける)
d = dir(media);
if isempty(d), error(vs.tr("録音が見つかりません: %s"), media); end
[~, stem] = fileparts(media);
key = sprintf("%s_%d_%d_%d", regexprep(stem, '[^\w-]', '_'), d.bytes, round(d.datenum * 86400), fs);
wav = fullfile(cacheDir, "rec_" + key + ".wav");
if isfile(wav), return; end
try                                              % audioread で読めればそれ (Windows は m4a・mp4 も読める)
    [x, f0] = audioread(media);
    x = mean(x, 2);
    if f0 ~= fs, x = resample(x, fs, f0); end
    audiowrite(wav, x, fs, BitsPerSample=16);
    return
catch
end
[st, msg] = system(sprintf('"%s" -y -loglevel error -i "%s" -vn -ac 1 -ar %d -c:a pcm_s16le "%s"', ...
    cfg.ffmpeg, media, fs, wav));
if st ~= 0 || ~isfile(wav)
    error(vs.tr("録音を読めませんでした (audioread でも ffmpeg でも):\n%s"), msg);
end
end

function cut = fillerCuts(transcript, s, e)
% 区間 [s e] の中の言いよどみの語の時刻 (語ごとの時刻がある文字起こしだけ)
cut = zeros(0, 2);
T = transcriptCache(transcript);
if isempty(T) || height(T.words) == 0, return; end
W = T.words(T.words.start >= s & T.words.end <= e, :);
[~, f] = vs.removeFillers(W.text);
cut = [W.start(f) - 0.02, W.end(f) + 0.02];
end

function an = cueAnchors(transcript, s, e, nChars)
% 区間の中の字幕の区切りの [文字位置, 元の時刻] (区間の文字数に合わせて伸縮する)
an = [0, s];
T = transcriptCache(transcript);
if ~isempty(T)
    mid = (T.cues.start + T.cues.end) / 2;       % 区切りの中央が区間の中にあるものだけ (端が少し重なるものは除く)
    C = T.cues(mid >= s & mid <= e, :);
    if height(C) > 0
        len = strlength(C.text);
        cum = [0; cumsum(len)];
        if cum(end) > 0
            an = [cum(1:end-1) / cum(end) * nChars, max(C.start, s)];
        end
    end
end
an(:, 1) = round(an(:, 1)) + 1;
end

function T = transcriptCache(f)
% 同じ文字起こしを何度も読まないように覚えておく
persistent cache
if isempty(cache), cache = dictionary(strings(0, 1), cell(0, 1)); end
T = [];
if strlength(f) == 0 || ~isfile(f), return; end
if isKey(cache, f), T = cache{f}; return; end
T = slc.readTranscript(f);
cache{f} = T;
end
