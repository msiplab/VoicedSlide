function [ok, name] = hasCudaGpu()
% HASCUDAGPU  声の学習 (Style-Bert-VITS2) に使える NVIDIA の GPU があるか
%
%   [ok, name] = vs.hasCudaGpu()   % name は GPU の名前 (無ければ "")
%
%   nvidia-smi -L で調べる。GPU が無いと学習に何十時間もかかるので、アプリは学習の前に知らせる
%   (Windows の ARM の PC (Snapdragon) には NVIDIA の GPU が無い)。

name = "";
[st, out] = system("nvidia-smi -L");
ok = st == 0 && contains(out, "GPU");
if ok
    t = regexp(out, 'GPU \d+: ([^\(\r\n]+)', "tokens", "once");
    if ~isempty(t), name = strtrim(string(t{1})); end
end
end
