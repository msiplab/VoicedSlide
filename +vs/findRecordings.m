function [R, msgs, missing] = findRecordings(paths, transcriptDir)
% FINDRECORDINGS  過去の講義の録音と文字起こしの組を見つける
%
%   [R, msgs] = vs.findRecordings("C:\lectures\2025")              % フォルダ (下のフォルダも探す)
%   [R, msgs] = vs.findRecordings(["a\GMT…_Recording.m4a", "a\GMT…transcript.vtt", "b"])
%
%   R : table (media, transcript, name)。1 行が 1 回分の講義
%   録音: .m4a .mp4 .wav .mp3 .mov .aac、文字起こし: .vtt .srt .json (Whisper)
%   同じフォルダの中で、名前の先頭がいちばん長く一致する録音と文字起こしを組にする
%   (Zoom の「…_Recording.m4a」と「…_Recording.transcript.vtt」など)。
%   1 つの録音に複数の文字起こしがあれば、語ごとの時刻がある .json を優先する。
%   文字起こしのない録音は msgs に出し、missing (録音のパス) に返す (Whisper などで書き起こしが必要)。
%   transcriptDir を渡すと、そこにある「録音の名前.json / .vtt / .srt」(slc.transcribe の結果) も組にする。

arguments
    paths string
    transcriptDir string = ""
end

mediaExt = [".m4a", ".mp4", ".wav", ".mp3", ".mov", ".aac"];
textExt = [".vtt", ".srt", ".json"];
files = strings(0, 1);
for p = paths(:)'
    if isfolder(p)
        d = dir(fullfile(p, "**", "*.*"));
        d = d(~[d.isdir]);
        files = [files; string(fullfile({d.folder}, {d.name}))']; %#ok<AGROW>
    elseif isfile(p)
        files(end+1, 1) = string(p); %#ok<AGROW>
    end
end
files = unique(files, "stable");
[folder, stem, ext] = fileparts(files);
ext = lower(ext);
isMedia = ismember(ext, mediaExt);
isText = ismember(ext, textExt);

R = table(strings(0, 1), strings(0, 1), strings(0, 1), VariableNames=["media", "transcript", "name"]);
msgs = strings(0, 1);
for m = find(isMedia)'
    cand = find(isText & folder == folder(m));
    if isempty(cand), continue; end
    n = arrayfun(@(c) commonPrefix(stem(m), stem(c)), cand);
    if numel(cand) > 1 && max(n) < 3, continue; end    % どれとも名前が似ていない
    best = cand(n == max(n));
    j = best(ext(best) == ".json");
    if isempty(j), j = best(1); end
    R(end+1, :) = {files(m), files(j(1)), stem(m)}; %#ok<AGROW>
end
% 同じ文字起こしに録音が複数 (動画と音声だけのものなど) なら、音声だけのものを使う
[~, ~, g] = unique(R.transcript, "stable");
keep = true(height(R), 1);
for i = 1:max([g; 0])
    r = find(g == i);
    if numel(r) < 2, continue; end
    [~, ~, e] = fileparts(R.media(r));
    a = r(ismember(lower(e), [".m4a", ".wav", ".mp3", ".aac"]));
    if isempty(a), a = r(1); end
    keep(setdiff(r, a(1))) = false;
end
R = R(keep, :);
missing = strings(0, 1);
for m = find(isMedia)'                           % 同じフォルダに文字起こしが 1 つもない録音
    if ~any(R.media == files(m)) && ~any(folder(isText) == folder(m))
        t = "";
        if strlength(transcriptDir) > 0          % アプリで文字起こししたもの
            for e = [".json", ".vtt", ".srt"]
                if isfile(fullfile(transcriptDir, stem(m) + e)), t = string(fullfile(transcriptDir, stem(m) + e)); break; end
            end
        end
        if t ~= ""
            R(end+1, :) = {files(m), t, stem(m)}; %#ok<AGROW>
        else
            missing(end+1, 1) = files(m); %#ok<AGROW>
        end
    end
end
% 動画と音声だけのものが両方ある録音は、音声だけのものを使う (書き起こすのも、組になるのも音声のほう)
if ~isempty(missing)
    [f, ~, e] = fileparts(missing);
    audios = [missing(ismember(lower(e), [".m4a", ".wav", ".mp3", ".aac"])); R.media];
    [fa, ~, ea] = fileparts(audios);
    fa = fa(ismember(lower(ea), [".m4a", ".wav", ".mp3", ".aac"]));
    keep = ismember(lower(e), [".m4a", ".wav", ".mp3", ".aac"]) | ~ismember(f, fa);
    missing = missing(keep);
end
for m = missing'
    msgs(end+1, 1) = vs.tr("文字起こしがありません (「文字起こし」で作るか、Whisper などで書き起こしてください): ") + m; %#ok<AGROW>
end
end

function n = commonPrefix(a, b)
a = char(lower(a)); b = char(lower(b));
k = min(numel(a), numel(b));
n = find(a(1:k) ~= b(1:k), 1) - 1;
if isempty(n), n = k; end
end
