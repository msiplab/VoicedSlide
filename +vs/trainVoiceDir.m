function [d, synced] = trainVoiceDir(name, root)
% TRAINVOICEDIR  学習用の読み上げの声を置くフォルダ (ローカルだけ。外に出さない)
%
%   [d, synced] = vs.trainVoiceDir("lecturer")          % 既定の場所の下の lecturer
%   [d, synced] = vs.trainVoiceDir("lecturer", root)    % root の下
%
%   既定の root は同期されない場所: Linux・macOS は ~/.local/share/s2v/voice_train、
%   Windows は %LOCALAPPDATA%\s2v\voice_train。synced は、MATLAB Drive・OneDrive・Dropbox などの
%   同期フォルダの中なら true (学習用の声は本人の声なので、そこに置かない)。
%   フォルダは作り、Linux・macOS では本人だけが読める権限 (700) にする。

arguments
    name string = "lecturer"
    root string = ""
end
if root == ""
    if ispc, root = fullfile(string(getenv("LOCALAPPDATA")), "s2v", "voice_train");
    else, root = fullfile(string(getenv("HOME")), ".local", "share", "s2v", "voice_train");
    end
end
d = fullfile(root, regexprep(name, '[^\w-]', '_'));
synced = vs.isSyncedPath(d);
if ~isfolder(d), mkdir(d); end
if ~ispc, system(sprintf('chmod 700 "%s" "%s"', root, d)); end
end
