function tf = isNetworkPath(p)
% ISNETWORKPATH  ネットワークのドライブ (NAS・共有フォルダ) の中か
%
%   tf = vs.isNetworkPath("Z:\shogo\x.zip")
%   Windows: \\ で始まるか、ドライブの種類が Network。Linux・macOS: そのフォルダのファイルシステムが
%   nfs・cifs・smb など。学習用の声を書き出す前に確かめる (ほかの人が見られる場所かもしれないため)。

p = string(p); tf = false;
try
    if ispc
        if startsWith(p, "\\"), tf = true; return; end
        di = System.IO.DriveInfo(char(extractBefore(p, 2) + ":\"));
        tf = string(di.DriveType.ToString()) == "Network";
    else
        d = p; while strlength(d) > 1 && ~isfolder(d), d = string(fileparts(d)); end
        [st, out] = system(sprintf('stat -f -c %%T "%s" 2>/dev/null || stat -f %%T "%s"', d, d));
        tf = st == 0 && any(contains(lower(out), ["nfs", "cifs", "smb", "afp", "fuse.sshfs", "webdav"]));
    end
catch
end
end
