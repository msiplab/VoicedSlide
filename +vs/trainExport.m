function n = trainExport(d, zipFile, opts)
% TRAINEXPORT  学習用の声のフォルダを 1 つのファイルにまとめる (別の PC で学習するとき。USB メモリなどで運ぶ)
%
%   n = vs.trainExport(d, "E:\voice_train.s2vtrain", Passphrase="合言葉")   % 合言葉で暗号化 (アプリはいつもこれ)
%   n = vs.trainExport(d, "E:\voice_train.zip")   % 暗号化しない zip。n は入れた声の数
%
%   n = vs.trainExport(d, "Z:\me\v.zip", allowNetwork=true)  % ネットワークのドライブへ (確かめた後)
%
%   NNNN.wav・NNNN.txt・samples.list だけを入れる。同期フォルダ (vs.isSyncedPath) には書き出さない。
%   合言葉があれば、zip を slc.cryptFile (PBKDF2 + AES-256-GCM) で暗号化して書き出す (暗号化する前の zip は残さない)。
%   ネットワークのドライブ (vs.isNetworkPath) は、allowNetwork=true のときだけ。

arguments
    d string
    zipFile string
    opts.allowNetwork logical = false    % ネットワークのドライブ (NAS など) へも書き出す (利用者が確かめたとき)
    opts.Passphrase string = ""          % 合言葉 (あれば暗号化する)
end
if vs.isSyncedPath(zipFile)
    error("vs:synced", vs.tr("クラウドと同期されるフォルダには書き出せません (学習用の声は外に出さないため): %s"), zipFile);
end
if ~opts.allowNetwork && vs.isNetworkPath(zipFile)
    error("vs:network", vs.tr("ネットワークのドライブです。ほかの人が見られない場所か確かめてください: %s"), zipFile);
end
vs.trainSave(d);                                         % 一覧を作り直しておく
f = [dir(fullfile(d, "*.wav")); dir(fullfile(d, "*.txt"))];
keep = ~cellfun(@isempty, regexp({f.name}, '^\d{4}\.(wav|txt)$'));
names = [string({f(keep).name}), "samples.list"];
if strlength(opts.Passphrase) == 0
    zip(zipFile, cellstr(names), d);
    if ~ispc, system(sprintf('chmod 600 "%s"', zipFile)); end
else
    plain = fullfile(d, ".export.zip");                     % 本人だけが読める保存先の中で作り、暗号化したら消す
    c = onCleanup(@() deleteIf(plain));
    zip(plain, cellstr(names), d);
    slc.cryptFile("encrypt", plain, zipFile, Passphrase=opts.Passphrase);
end
n = nnz(endsWith(names, ".wav"));
end

function deleteIf(f)
if isfile(f), delete(f); end
end
