function [d, n, got] = trainImport(zipFile, name, opts)
% TRAINIMPORT  別の PC で録った学習用の声 (vs.trainExport のファイル) を、この PC の同期されないフォルダに取り込む
%
%   [d, n] = vs.trainImport("E:\voice_train.s2vtrain", "voicedslide-tutorial", Passphrase="合言葉")   % 暗号化したもの
%   [d, n] = vs.trainImport("E:\voice_train.zip", "voicedslide-tutorial")   % d = 取り込んだフォルダ、n = 声の数
%   [d, n, got] = vs.trainImport(...)   % got = 取り込んだ声のファイル名 (NNNN.wav)。窓が数と置き換えを示す
%   tf = vs.trainImport("E:\voice_train.s2vtrain")                          % 暗号化してあるか (合言葉を聞くか決める)
%
%   vs.trainVoiceDir(name) に展開し (同じ番号のファイルは置き換える)、本人だけが読める権限にして、
%   学習の一覧 samples.list を作り直す (WAV は一覧からの相対)。

arguments
    zipFile string
    name string = ""
    opts.Passphrase string = ""
end
enc = isEncrypted(zipFile);
if nargin < 2, d = enc; return; end
d = vs.trainVoiceDir(name);
if enc                                                       % 合言葉で開いた zip は保存先の中に置き、展開したら消す
    if strlength(opts.Passphrase) == 0, error("vs:trainPass", "%s", vs.tr("暗号化した学習用の声です。合言葉が要ります")); end
    plain = fullfile(d, ".import.zip");
    c = onCleanup(@() deleteIf(plain));
    slc.cryptFile("decrypt", zipFile, plain, Passphrase=opts.Passphrase);
    zipFile = plain;
end
files = string(unzip(zipFile, d));
bad = files(~endsWith(files, [".wav", ".txt", ".list"]));
for b = bad(:)', delete(b); end                              % 声と文と一覧のほかは入れない
if ~ispc, system(sprintf('chmod 600 "%s"/*', d)); end
vs.trainSave(d);
n = numel(dir(fullfile(d, "*.wav")));
[~, nm, ext] = fileparts(files(endsWith(files, ".wav") & isfile(files)));
got = sort(nm + ext);
end

function tf = isEncrypted(f)
% slc.cryptFile で暗号化したファイルか (先頭が "SLCENC1")
fid = fopen(f, "r"); if fid < 0, tf = false; return; end
b = fread(fid, 7, "*char")'; fclose(fid);
tf = strcmp(b, 'SLCENC1');
end

function deleteIf(f)
if isfile(f), delete(f); end
end
