function d = exportStartDir()
% EXPORTSTARTDIR  学習用の声を書き出すときに、保存の画面が最初に開くフォルダ
%
%   USB メモリなど取り外せるドライブがあればそこ。なければ同期されない場所 (Windows: C:\Users\<名前>、
%   ほか: ホーム)。ドキュメントやデスクトップは OneDrive の下にあることがあるので使わない。

d = "";
try
    if ispc
        drives = System.IO.DriveInfo.GetDrives();
        for k = 1:drives.Length
            di = drives(k);
            if string(di.DriveType.ToString()) == "Removable" && di.IsReady, d = string(char(di.RootDirectory.FullName)); return; end
        end
    else
        for base = ["/media/" + getenv("USER"), "/run/media/" + getenv("USER"), "/Volumes"]
            f = dir(base); f = f([f.isdir] & ~startsWith({f.name}, ".") & ~strcmp({f.name}, "Macintosh HD"));
            if ~isempty(f), d = string(fullfile(base, f(1).name)); return; end
        end
    end
catch
end
d = string(getenv("USERPROFILE")); if d == "", d = string(getenv("HOME")); end
end
