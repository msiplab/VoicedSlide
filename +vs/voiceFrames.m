function [on, e, noiseDb, hop] = voiceFrames(x, fs)
% VOICEFRAMES  録った音の 30 ms ごとの大きさと、話している所 (学習用の声の自動で止める・切り出し・確かめで共通)
%
%   [on, e, noiseDb, hop] = vs.voiceFrames(x, fs)
%
%   x       : 録った音 (int16 か -1〜1)
%   on      : 話している 30 ms (論理の行ベクトル)
%   e       : 30 ms ごとの RMS (dBFS)
%   noiseDb : 雑音 (e の下から 10% の点)
%   hop     : 30 ms のサンプル数
%   話している所は「雑音 + 8 dB」「いちばん大きい所 - 35 dB」「-55 dBFS」のいちばん高い値を超える所。
%   前は「雑音 + 15 dB か -50 dBFS」で、雑音が大きい (声との差 20 dB ほど) と、文の終わりの小さい声を声と
%   見なさず、話している途中で止まる・終わりの間を誤って測るおそれがあった (マイクのテストと同じ)

if isinteger(x), x = double(x) / 32768; end
x = x(:);
hop = round(0.03 * fs); nF = floor(numel(x) / hop);
if nF == 0, on = false(1, 0); e = zeros(1, 0); noiseDb = -Inf; return; end
e = 20 * log10(max(sqrt(mean(reshape(x(1:nF * hop), hop, nF).^2, 1)), 1e-9));
noiseDb = prctile(e, 10);
on = e > max([noiseDb + 8, max(e) - 35, -55]);
end
