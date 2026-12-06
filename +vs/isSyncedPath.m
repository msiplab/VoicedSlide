function tf = isSyncedPath(p)
% ISSYNCEDPATH  クラウドと同期されるフォルダ (MATLAB Drive・OneDrive・Dropbox・Google Drive・iCloud) の中か
%
%   tf = vs.isSyncedPath("C:\Users\me\OneDrive\x.zip")   % true
%   学習用の声 (本人の声) は外に出さないので、そこに置かない・書き出さない。

% Google ドライブ for desktop は仮想ドライブ (G:\マイドライブ など) なので、ドライブ名でなくフォルダの名前で見る
tf = any(contains(lower(string(p)), lower(["MATLAB-Drive", "MATLAB Drive", "OneDrive", "Dropbox", ...
    "Google Drive", "GoogleDrive", "My Drive", "マイドライブ", "Shared drives", "共有ドライブ", "iCloud", "iCloudDrive"])));
end
