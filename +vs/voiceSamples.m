function list = voiceSamples(segmentFile, cfg, outDir, n, opts)
% VOICESAMPLES  録音の区間の表から、声を似せる音声合成 (GPT-SoVITS など) 用の見本を切り出す
%
%   list = vs.voiceSamples("lecture_segments.csv", cfg, "out/voice", 20)
%
%   区間の表でスライドに割り当てた文 (講師の説明である見込みが高い) から、長さ 4〜9 秒の文を
%   n 個まで選び、<outDir>/sample_NNN.wav (cfg.sampleRate、音量をそろえる) と、その文を書いた
%   <outDir>/sample_NNN.txt に保存する。list は WAV のパス (話している割合の高い順)。
%   <outDir>/samples.list に「WAV|speaker|ja|文」の一覧 (GPT-SoVITS の学習用の形) も書く。
%   学生の声などが入っていないか、必ず人が聞いて確かめること (話者名のない文字起こしでは見分けられない)。
%   音声も文も PC の外に出さない。
%
%   学習用 (Style-Bert-VITS2 など) には unit="cue" と余白を使う:
%     vs.voiceSamples(表, cfg, 出力先, 600, unit="cue", minSec=2, maxSec=12, padAfter=0.35, padBefore=0.1, ...
%                      onlyAssigned=false, transcript="<VAD 付きで書き起こした json>")
%   文 (unit="sentence") の時刻は文字起こしの区切りの中を文字数の比で割った推定なので、語の途中で切れやすい。
%   学習の声の終わりが切れていると、モデルが文の終わり (「です」「ます」) を落とすようになった (2026-10-15)。
%   "cue" は区切り (Whisper の segment) をそのまま使い、前後に余白を付ける (前後の区切りには重ねない)。
%   講義では区切りの直後も話し続けていることが多いので、minPause (0.2 秒など) で、終わりの後に
%   本当に間がある (話し終えている) 区切りだけを選ぶ。
%   言いよどみは切り取らず、音量だけそろえる (文と音声を食い違わせないため)。

arguments
    segmentFile string
    cfg struct
    outDir string
    n double = 20
    opts.minSec double = 4
    opts.maxSec double = 9
    opts.onlyAssigned logical = true    % false: 区間の表の録音の、講義全体の文から選ぶ (学習用に多く集める)
    opts.unit string {mustBeMember(opts.unit, ["sentence", "cue"])} = "sentence"
    opts.padBefore double = 0           % unit="cue": 区切りの前に付ける余白 (秒)
    opts.padAfter double = 0            % unit="cue": 区切りの後に付ける余白 (秒)
    opts.transcript string = ""         % 使う文字起こし (空なら区間の表のもの)。VAD 付きで書き起こし直したものなど
    opts.minPause double = 0            % unit="cue": 終わりの後にこの秒数以上の間 (無音) がある区切りだけ使う
end

G = vs.readSegments(segmentFile);
if ~isfolder(outDir), mkdir(outDir); end
R = unique(G(:, ["media", "transcript"]), "stable");
R.name = strings(height(R), 1);
if opts.transcript ~= "", R.transcript(:) = opts.transcript; end
fs = cfg.sampleRate;
if opts.unit == "cue"
    list = cueSamples(G, R, cfg, outDir, n, opts);
    return
end
U = vs.transcriptUnits(R);
cand = table(strings(0, 1), strings(0, 1), zeros(0, 1), zeros(0, 1), strings(0, 1), zeros(0, 1), ...
    VariableNames=["media", "transcript", "start", "end", "text", "active"]);
for i = 1:height(U)
    d = U.end(i) - U.start(i);
    if d < opts.minSec || d > opts.maxSec, continue; end
    m = R.media(U.src(i));
    mid = (U.start(i) + U.end(i)) / 2;
    if opts.onlyAssigned && ~any(G.media == m & G.start <= mid & G.end >= mid), continue; end   % スライドに割り当てた文だけ
    cand(end+1, :) = {m, R.transcript(U.src(i)), U.start(i), U.end(i), U.text(i), NaN}; %#ok<AGROW>
end
if height(cand) == 0, error("vs:voiceSamples", vs.tr("%g〜%g 秒の文が見つかりません。"), opts.minSec, opts.maxSec); end
% 話している割合 (20 ms ごとの RMS が最大の 1/10 を超える割合) で選ぶ。雑音や間の多い文を避ける
cache = fullfile(outDir, "cache");
wavs = strings(height(cand), 1); x = cell(height(cand), 1);
for i = 1:height(cand)
    G1 = table(1, cand.media(i), cand.transcript(i), cand.start(i), cand.end(i), cand.text(i), ...
        VariableNames=["slide", "media", "transcript", "start", "end", "text"]);
    y = vs.recordingAudio(G1, cfg, cache);
    hop = round(0.02 * fs); nF = floor(numel(y) / hop);
    r = sqrt(mean(reshape(y(1:nF * hop), hop, nF).^2, 1));
    cand.active(i) = mean(r > max(r) / 10);
    x{i} = y;
end
[~, ord] = sort(cand.active, "descend");
ord = ord(1:min(n, numel(ord)));
lines = strings(numel(ord), 1);
for j = 1:numel(ord)
    i = ord(j);
    wavs(j) = fullfile(outDir, sprintf("sample_%03d.wav", j));
    audiowrite(wavs(j), x{i}, fs, BitsPerSample=16);
    writelines(cand.text(i), replace(wavs(j), ".wav", ".txt"), Encoding="UTF-8");
    lines(j) = wavs(j) + "|lecturer|ja|" + cand.text(i);
end
writelines(lines, fullfile(outDir, "samples.list"), Encoding="UTF-8");
list = wavs(1:numel(ord));
end

function list = cueSamples(G, R, cfg, outDir, n, opts)
% 文字起こしの区切りをそのまま単位にして、前後に余白を付けて切り出す (学習用)
fs = cfg.sampleRate;
hop = round(0.02 * fs);
items = cell(0, 3);   % {y, text, active}
for r = 1:height(R)
    T = slc.readTranscript(R.transcript(r));
    C = T.cues;
    x = mediaAudio(R.media(r), cfg, fullfile(outDir, "cache"));
    for i = 1:height(C)
        d = C.end(i) - C.start(i);
        if d < opts.minSec || d > opts.maxSec || strlength(strtrim(C.text(i))) == 0, continue; end
        mid = (C.start(i) + C.end(i)) / 2;
        if opts.onlyAssigned && ~any(G.media == R.media(r) & G.start <= mid & G.end >= mid), continue; end
        s = C.start(i) - opts.padBefore; e = C.end(i) + opts.padAfter;
        if i > 1, s = max(s, C.end(i-1)); end                 % 前後の区切りには重ねない
        if i < height(C), e = min(e, C.start(i+1)); end
        a = max(1, round(s * fs) + 1); b = min(numel(x), round(e * fs));
        if b <= a, continue; end
        y = x(a:b);
        nF = floor(numel(y) / hop);
        rr = sqrt(mean(reshape(y(1:nF * hop), hop, nF).^2, 1));
        if opts.minPause > 0                                  % 終わりの後の間: 最大の -35 dB より小さい音が続く長さ
            loud = find(rr > max(rr) * 10^(-35/20), 1, "last");
            if (nF - loud) * 0.02 < opts.minPause, continue; end
        end
        y = vs.levelAudio(y, fs);
        items(end+1, :) = {y, strtrim(C.text(i)), mean(rr > max(rr) / 10)}; %#ok<AGROW>
    end
end
if isempty(items), error("vs:voiceSamples", vs.tr("%g〜%g 秒の区切りが見つかりません。"), opts.minSec, opts.maxSec); end
[~, ord] = sort([items{:, 3}], "descend");
ord = ord(1:min(n, numel(ord)));
list = strings(numel(ord), 1); lines = list;
for j = 1:numel(ord)
    list(j) = fullfile(outDir, sprintf("sample_%03d.wav", j));
    audiowrite(list(j), items{ord(j), 1}, fs, BitsPerSample=16);
    writelines(items{ord(j), 2}, replace(list(j), ".wav", ".txt"), Encoding="UTF-8");
    lines(j) = list(j) + "|lecturer|ja|" + items{ord(j), 2};
end
writelines(lines, fullfile(outDir, "samples.list"), Encoding="UTF-8");
end

function x = mediaAudio(media, cfg, cacheDir)
% 録音全体を cfg.sampleRate のモノラルで読む (vs.recordingAudio と同じキャッシュを使う)
G1 = table(1, media, "", 0, 0.05, "", VariableNames=["slide", "media", "transcript", "start", "end", "text"]);
vs.recordingAudio(G1, cfg, cacheDir);                       % キャッシュの WAV を作る
[~, stem] = fileparts(media);
f = dir(fullfile(cacheDir, "rec_" + regexprep(stem, '[^\w-]', '_') + "_*_" + cfg.sampleRate + ".wav"));
[~, k] = max([f.datenum]);
x = audioread(fullfile(f(k).folder, f(k).name));
end
