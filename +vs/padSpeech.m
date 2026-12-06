function [y, durF, speech] = padSpeech(y, padBefore, padAfter, fs, fps, silentDur)
% PADSPEECH  発話の前後に無音を付け、フレーム境界まで無音で埋める
%
%   [y, durF, speech] = vs.padSpeech(y, padBefore, padAfter, fs, fps, silentDur)
%
%   y      : 発話 (列ベクトル)。空ならセリフなしとして silentDur 秒の無音にする
%   durF   : クリップの長さ (フレーム数)
%   speech : クリップ先頭から見た発話区間 [開始 終了] (秒)。セリフなしは []
%
%   fs / fps は整数であること (1 フレームあたりのサンプル数が整数)。

spf = fs / fps;
if spf ~= round(spf)
    error(vs.tr("fs/fps が整数になりません (fs=%g, fps=%g)"), fs, fps);
end
if isempty(y)
    y = zeros(round(silentDur * fs), 1);
    speech = [];
else
    nb = round(padBefore * fs);
    speech = [nb, nb + numel(y)] / fs;
    y = [zeros(nb, 1); y(:); zeros(round(padAfter * fs), 1)];
end
durF = max(1, ceil(numel(y) / spf));
y(end+1:durF * spf, 1) = 0;
end
