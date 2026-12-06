function f = writeTake(cfg, k, x, fsRec, clicks)
% WRITETAKE  アフレコで吹き込んだスライド k の音声と、録音中のクリックを保存する
%
%   f = vs.writeTake(cfg, k, x, fsRec, clicks)
%
%   x      : 録音した音声 (列ベクトル。加工しない)
%   fsRec  : 録音の標本化周波数
%   clicks : 録音中にスライドをクリックした [時刻 (録音の先頭からの秒), x, y] (ページ比率)。なければ []
%   保存先は <cfg.outDir>/takes/slideNN.wav と slideNN_clicks.csv (vs.takeFile)。
%   前の吹き込みがあれば slideNN_prev.wav / slideNN_prev_clicks.csv に残す (1 回分だけ)。

arguments
    cfg struct
    k (1,1) double
    x double
    fsRec (1,1) double
    clicks double = zeros(0, 3)
end

f = vs.takeFile(cfg, k);
d = fileparts(f.wav);
if ~isfolder(d), mkdir(d); end
if isfile(f.wav)
    movefile(f.wav, f.prevWav, "f");
    if isfile(f.clicks), movefile(f.clicks, f.prevClicks, "f"); end
end
x = mean(x, 2);
pk = max(abs(x));
if pk > 1, x = x / pk; end                       % 16 ビットで書けるように
audiowrite(f.wav, x, fsRec, BitsPerSample=16);
if isempty(clicks), clicks = zeros(0, 3); end
writetable(array2table(clicks, VariableNames=["time", "x", "y"]), f.clicks);
end
