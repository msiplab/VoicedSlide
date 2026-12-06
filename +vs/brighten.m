function y = brighten(x, fs, gainDb)
% BRIGHTEN  こもった声を明るくする (高域を持ち上げ、低域を少し下げ、80 Hz より下のうなりを切る)
%
%   y = vs.brighten(x, fs, 6)     % 2.5 kHz より上を +6 dB、250 Hz より下を -3 dB
%
%   講義の録音 (Zoom の圧縮・教室の響き) と、それをまねた合成の声は、高い音が少なく低い音が多い。
%   Audio Toolbox の designShelvingEQ で棚型の EQ を作り、80 Hz の 2 次の高域通過と組み合わせる。
%   話している部分の RMS は元と同じにそろえる。gainDb が 0 以下なら何もしない。

arguments
    x double
    fs (1,1) double
    gainDb (1,1) double = 6
end
y = x;
if gainDb <= 0 || isempty(x), return; end
r0 = activeRms(x);
[bH, aH] = designShelvingEQ(gainDb, 0.7, 2500 / (fs / 2), "hi", Orientation="row");
[bL, aL] = designShelvingEQ(-gainDb / 2, 0.7, 250 / (fs / 2), "lo", Orientation="row");
[bP, aP] = butter(2, 80 / (fs / 2), "high");
y = filter(bP, aP, filter(bL, aL, filter(bH, aH, x)));
r1 = activeRms(y);
if r1 > 0, y = y * (r0 / r1); end
pk = max(abs(y));
if pk > 0.99, y = y * (0.99 / pk); end
end

function r = activeRms(x)
a = abs(x) > 0.02 * max(abs(x));
r = sqrt(mean(x(a).^2));
end
