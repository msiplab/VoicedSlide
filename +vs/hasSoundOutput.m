function [ok, why] = hasSoundOutput()
% HASSOUNDOUTPUT  この PC で音が聞こえる出力があるか (試聴・録った声の再生が、音の出口のない所に流れていないか)
%
%   [ok, why] = vs.hasSoundOutput()
%
%   Linux: PulseAudio の既定の出力が null シンク (auto_null など。音の機器が使えないときに作られる、出口のない仮の出力)
%   なら ok = false。VNC などで遠くから使っているときにも多い (VNC は音を送らない)。
%   ほか: audiodevinfo に出力の機器がなければ ok = false。調べられないときは ok = true (止めない)。
%   結果は MATLAB を閉じるまでとっておく。

persistent cache
if ~isempty(cache), ok = cache.ok; why = cache.why; return; end
ok = true; why = "";
try
    if isunix && ~ismac
        [st, out] = system("pactl info 2>/dev/null");
        if st == 0
            sink = regexp(string(out), "Default Sink:\s*(\S+)", "tokens", "once");
            if ~isempty(sink) && contains(lower(sink{1}), "null")
                ok = false;
                why = vs.tr("この PC には音を出す機器がない (音は出口のない仮の出力に流れています)");
            end
        end
    end
    if ok
        d = audiodevinfo;
        if isempty(d.output)
            ok = false; why = vs.tr("この PC には音を出す機器がありません");
        end
    end
catch
end
cache = struct(ok=ok, why=why);
end
