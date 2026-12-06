function [list, minutes] = trainSave(d, i, x, fs, text)
% TRAINSAVE  学習用の読み上げの i 番目の文を保存し、学習の一覧 (samples.list) を作り直す
%
%   [list, minutes] = vs.trainSave(d, i, x, fs, "読んだ文")   % d は vs.trainVoiceDir のフォルダ
%   [list, minutes] = vs.trainSave(d)                          % 一覧を作り直すだけ
%
%   <d>/NNNN.wav と NNNN.txt に保存し、<d>/samples.list (「NNNN.wav|lecturer|ja|文」。WAV は一覧からの相対なので、
%   フォルダごと別の PC (Windows で録って Linux で学習など) にコピーして使える。
%   tools/sbv2_train.py・sovits_train.py の --list に渡す形) を書く。minutes は集めた声の合計 (分)。
%   ローカルのファイルだけ。Linux・macOS では本人だけが読める権限 (600) にする。

arguments
    d string
    i double = []
    x double = []
    fs double = 48000
    text string = ""
end
if ~isempty(i)
    w = fullfile(d, sprintf("%04d.wav", i));
    audiowrite(w, x(:), fs, BitsPerSample=16);
    writelines(text, replace(w, ".wav", ".txt"), Encoding="UTF-8");
    if ~ispc, system(sprintf('chmod 600 "%s" "%s"', w, replace(w, ".wav", ".txt"))); end
end
f = dir(fullfile(d, "*.wav"));
f = f(~cellfun(@isempty, regexp({f.name}, '^\d{4}\.wav$')));
lines = strings(numel(f), 1); sec = 0;
for k = 1:numel(f)
    w = string(fullfile(f(k).folder, f(k).name));
    t = replace(w, ".wav", ".txt");
    if ~isfile(t), continue; end
    lines(k) = string(f(k).name) + "|lecturer|ja|" + strtrim(join(readlines(t, Encoding="UTF-8"), ""));   % 一覧からの相対 (フォルダごと別の PC にコピーして使える)
    sec = sec + audioinfo(w).Duration;
end
lines = lines(strlength(lines) > 0);
list = fullfile(d, "samples.list");
if isempty(lines), writelines("", list, Encoding="UTF-8"); else, writelines(lines, list, Encoding="UTF-8"); end
if ~ispc, system(sprintf('chmod 600 "%s"', list)); end
minutes = sec / 60;
end
