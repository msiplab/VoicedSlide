function clips = buildClips(S, imgs, cfg, D, audDir, progress)
% BUILDCLIPS  スライドごとに音声を作って WAV に保存し、タイムライン (clips) を作る
%
%   clips = vs.buildClips(S, imgs, cfg, D, audDir)
%   clips = vs.buildClips(S, imgs, cfg, D, audDir, @(k, n) ...)   % 進捗コールバック
%
%   S    : slc.readScript のセリフ table (ポインタ指定 [*...] を含んでよい)
%   imgs : スライド画像のパス (string 配列)
%   D    : 読み替え辞書 (slc.readDict)
%   cfg.voiceSource: "tts" (音声合成) / "recording" (過去の講義の録音。cfg.segmentFile の区間。
%     区間のないスライドは cfg.recFallback: "tts" でセリフを音声合成で読む、"silent" で無音) /
%     "takes" (アフレコ。<outDir>/takes の吹き込み。録音中のクリックがあればポインタはそれを使う。
%     吹き込みのないスライドは cfg.takeFallback: "tts" で音声合成、"silent" で無音)
%
%   clips(k) のフィールド:
%     img, wav, start, dur (フレーム), fs,
%     text   … 音声の言語 (cfg.audioLang) のセリフ。マーカーを除いたもの
%     texts  … 字幕用の両言語のセリフ (texts.ja / texts.en。マーカーを除いたもの)
%     speech … 発話区間 [開始 終了] (タイムライン先頭からの秒)
%     marks  … ポインタ指定 (slc.parseMarkers の結果に t = クリップ先頭からの秒 を追加)
%     pointer… ポインタのイベント (slc.resolvePointers で設定)
%     cb     … 画像の中でスライドが占める範囲 [x0 y0 w h] (vs.makeTimeline で設定)
%     synth  … 音声合成で作った音声か (録音・アフレコと混ざるとき、動画に「合成音声」の印を出す)
%     sounds … セリフの効果音の印 [!名前] (t = クリップ先頭からの秒, name。vs.soundLayers が鳴らす)

arguments
    S, imgs, cfg, D, audDir
    progress = []
end

if ~isfolder(audDir), mkdir(audDir); end
cacheDir = fullfile(audDir, "cache");
n = numel(imgs);
fs = cfg.sampleRate;
startF = 0;
noMarks = repmat(struct(pos=0, kind="", word="", x=NaN, y=NaN, t=0), 0, 1);
clips = repmat(struct(img="", wav="", start=0, dur=0, fs=fs, text="", texts=struct(ja="", en=""), ...
    speech=[], marks=noMarks, pointer=[], cb=[0 0 cfg.width cfg.height], synth=false, ...
    sounds=repmat(struct(t=0, name=""), 0, 1)), n, 1);
textVar = slc.langVar(cfg.audioLang);
useRec = isfield(cfg, "voiceSource") && cfg.voiceSource == "recording";
useTakes = isfield(cfg, "voiceSource") && cfg.voiceSource == "takes";   % アフレコ (自分で吹き込んだ音声)
if useRec                                        % 過去の講義の録音を切り貼りする (音声合成を使わない)
    if strlength(cfg.segmentFile) == 0 || ~isfile(cfg.segmentFile)
        error(vs.tr("録音の区間の表がありません (「自動生成」タブの「録音から整理」で作ってください)。"));
    end
    Gall = vs.readSegments(cfg.segmentFile);
end
if ismember("lang", D.Properties.VariableNames)
    D = D(D.lang == cfg.audioLang, :);          % 音声の言語の読み替えだけを使う
elseif cfg.audioLang ~= "ja"
    D = D([], :);
end
% 音声合成だけで作るときは、足りないキャッシュを先に並べて作る (1 枚ずつの処理はキャッシュを読むだけになる。
% 並べてよいエンジンだけ: slc.ttsJobs)
if ~useRec && ~useTakes && slc.ttsJobs(cfg) > 1
    jobs = {};
    for k = 1:min(n, height(S))
        [plain, marks, sounds] = slc.parseMarkers(S.(textVar)(k));
        tts = ttsPositions(plain, marks, sounds, D);
        if strlength(tts) > 0, jobs{end + 1} = {k, tts, cfg.rate * pick(S.rate(k), 1), cfg, cacheDir}; end %#ok<AGROW>
    end
    if ~isfolder(cacheDir), mkdir(cacheDir); end
    % runParallel は (できた数 0〜n, 全体) で呼ぶ。progress は下のループと同じ (何番目 1〜n, 全体) なので 1 から数え直す
    % (0 のまま渡すと、アプリの進捗 (k - 1) / n が負になり止まっていた。WinRT など並べるエンジンで。2026-11-26)
    pp = [];
    if ~isempty(progress), pp = @(done, total) progress(min(done + 1, total), total); end
    slc.runParallel(@slc.speechAudio, jobs, MaxJobs=slc.ttsJobs(cfg), Progress=pp);
end
for k = 1:n
    if ~isempty(progress), progress(k, n); end
    if k <= height(S), row = S(k, :); else, row = slc.emptyScript(1); end
    [plain, marks, sounds] = slc.parseMarkers(row.(textVar));
    rate = cfg.rate * pick(row.rate, 1);
    took = false; clicks = zeros(0, 3); synth = false;   % synth: 音声合成で作った音声か (合成音声の印に使う)
    if useTakes
        [y, clicks, took] = vs.takeAudio(cfg, k);
    end
    if took
        words = zeros(0, 2);                     % 語の時刻はない (印の時刻は文字数の比で推定)
        if abs(rate - 1) > 1e-6 && ~isempty(y)
            y = stretchAudio(y, rate);
            clicks(:, 1) = clicks(:, 1) / rate;
        end
        tts = plain; ttsPos = [marks.pos]; sPos = [sounds.pos];
        if ~isempty(clicks)                      % 録音中のクリックがあれば、それでポインタを指す
            marks = repmat(struct(pos=1, kind="xy", word="", x=NaN, y=NaN), size(clicks, 1), 1);
            for i = 1:size(clicks, 1), marks(i).x = clicks(i, 2); marks(i).y = clicks(i, 3); end
            ttsPos = ones(1, size(clicks, 1));
        end
    elseif useTakes && cfg.takeFallback == "silent"
        y = zeros(0, 1); words = zeros(0, 2); tts = plain; ttsPos = [marks.pos]; sPos = [sounds.pos];
    elseif useRec && ~any(Gall.slide == k) && isfield(cfg, "recFallback") && cfg.recFallback == "tts"
        [tts, ttsPos, sPos] = ttsPositions(plain, marks, sounds, D);    % 区間のないスライドは、セリフを音声合成で読む
        [y, words] = slc.speechAudio(k, tts, rate, cfg, cacheDir);
        synth = true;
    elseif useRec
        [y, words] = vs.recordingAudio(Gall(Gall.slide == k, :), cfg, fullfile(audDir, "recordings"));
        if abs(rate - 1) > 1e-6 && ~isempty(y)
            y = stretchAudio(y, rate);           % ピッチを変えずに速さだけ変える
            words(:, 2) = words(:, 2) / rate;
        end
        tts = plain; ttsPos = [marks.pos]; sPos = [sounds.pos];       % 印の位置は区間の文 (= セリフ) の中の位置
    else
        [tts, ttsPos, sPos] = ttsPositions(plain, marks, sounds, D);
        [y, words] = slc.speechAudio(k, tts, rate, cfg, cacheDir);
        synth = true;
    end
    synth = synth && ~isempty(y);
    % 講義の録音・吹き込み・それをまねた合成の声 (GPT-SoVITS) はこもりやすいので明るくする (cfg.voiceBright dB)
    human = useRec || took;
    if isfield(cfg, "voiceBright") && cfg.voiceBright > 0 && ~isempty(y) && (human || (synth && ismember(cfg.ttsEngine, ["sovits", "sbv2"])))
        y = vs.brighten(y, fs, cfg.voiceBright);
    end
    speechSec = numel(y) / fs;
    pb = pick(row.padBefore, cfg.padBefore);
    [y, durF, speech] = vs.padSpeech(y, pb, pick(row.padAfter, cfg.padAfter), ...
        fs, cfg.fps, cfg.silentDur);

    wav = fullfile(audDir, sprintf("slide%02d.wav", k));
    audiowrite(wav, y, fs, BitsPerSample=16);

    for i = 1:numel(marks)
        if ~isempty(clicks)
            marks(i).t = pb + clicks(i, 1);
        else
            marks(i).t = pb + slc.markTime(ttsPos(i), words, strlength(tts), speechSec);
        end
    end
    if isempty(marks), marks = noMarks; end
    snd = repmat(struct(t=0, name=""), numel(sounds), 1);
    for i = 1:numel(sounds)                      % 効果音の印も、語の時刻 (なければ文字数の比) で時刻にする
        snd(i) = struct(t=pb + slc.markTime(sPos(i), words, strlength(tts), speechSec), name=sounds(i).name);
    end

    clips(k).img    = string(imgs(k));
    clips(k).wav    = string(wav);
    clips(k).start  = startF;
    clips(k).dur    = durF;
    clips(k).text   = plain;
    clips(k).texts  = struct(ja=slc.parseMarkers(row.text), en=slc.parseMarkers(row.textEn));
    clips(k).speech = startF / cfg.fps + speech;
    clips(k).marks  = marks;
    clips(k).synth  = synth;
    clips(k).sounds = snd;
    startF = startF + durF;
end
end

function [tts, ttsPos, sPos] = ttsPositions(plain, marks, sounds, D)
% 読み替え辞書を当て、ポインタの印と効果音の印の位置を読み替えた文の位置に移す
pm = struct(pos=num2cell([[marks.pos], [sounds.pos]]'));
[tts, p] = slc.ttsText(plain, pm, D);
ttsPos = p(1:numel(marks))'; sPos = p(numel(marks) + 1:end)';
end

function v = pick(v, default)
if isnan(v), v = default; end
end
