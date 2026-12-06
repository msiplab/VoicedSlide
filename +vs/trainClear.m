function n = trainClear(d)
% TRAINCLEAR  学習用の声の保存先にある録った声 (NNNN.wav・NNNN.txt) をすべて消し、学習の一覧 (samples.list) を空にする
%
%   n = vs.trainClear(d)   % d は vs.trainVoiceDir のフォルダ。n は消した声の数
%
%   消すのは vs.trainSave が書いた形の名前のファイルだけ (保存先に利用者が置いたほかのファイルには触れない)。
%   窓の［録った声をすべて消す…］が、確かめてから呼ぶ (録った声のリセット)。

arguments
    d string
end
n = 0;
if ~isfolder(d), return; end
f = dir(fullfile(d, "*.*"));
f = f(~[f.isdir]);
for k = 1:numel(f)
    if isempty(regexp(f(k).name, '^\d{4}\.(wav|txt)$', "once")), continue; end
    delete(fullfile(f(k).folder, f(k).name));
    n = n + endsWith(f(k).name, ".wav");
end
vs.trainSave(d);                                 % 一覧を作り直す (空になる)
end
