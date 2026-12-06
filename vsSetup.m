function root = vsSetup(opts)
% VSSETUP  VoicedSlide と、共通の部品 SlideCore (+slc) をパスに加える
%
%   vsSetup                  % 起動前に 1 回呼ぶ (VoicedSlideApp も自動で呼ぶ)
%   root = vsSetup(Quiet=true)
%
%   SlideCore は別のリポジトリ (https://github.com/msiplab/SlideCore)。AnimatedSlide と共通の処理 (台本・tex・PDF と
%   指し棒の位置・声の合成・聞き取り・設定) を持つ。+slc は次の順に探す: このフォルダの SlideCore
%   (MATLAB Drive で配る形。同梱) → ../SlideCore (隣のフォルダ。開発用に git clone) → 環境変数 SLIDECORE_ROOT。
%   見つからなければエラー。

arguments
    opts.Quiet logical = false
end
minCore = "0.19.0";
root = string(fileparts(mfilename("fullpath")));
if isdeployed, return; end                            % 単独アプリ (tools/buildApp): +vs と +slc は組み込み済み。パスは変えられない
addpath(root);
% 自分の SlideCore (同梱 → 隣 → 環境変数) があれば、それをパスの先頭に置く (もう一方のアプリの SlideCore が先にあっても、
% 自分の版を使う)。見つからなければ、パスにある SlideCore を使う。
% (以前は exist("slc.version", "file") でパス上かを見ていたが、R2026b はパッケージの関数に 0 を返すので、結果として
% いつも自分の SlideCore を足し直していた。その動きを意図として書き直した。2026-10-24)
cands = [fullfile(root, "SlideCore"); fullfile(fileparts(root), "SlideCore"); string(getenv("SLIDECORE_ROOT"))];
found = "";
for c = cands'
    if strlength(c) > 0 && isfile(fullfile(c, "+slc", "version.m"))
        found = c; break
    end
end
if found ~= ""
    addpath(found);
elseif isempty(which("slc.version"))
    error("vs:noSlideCore", ...
        "SlideCore (+slc) が見つかりません。このフォルダの SlideCore か、隣のフォルダ ../SlideCore " + ...
        "(git clone https://github.com/msiplab/SlideCore) に置くか、環境変数 SLIDECORE_ROOT で場所を指定してください。");
end
% パスに SlideCore が 2 つ以上あると (VoicedSlide と AnimatedSlide のツールボックスを両方入れた・Drive の 2 つのフォルダを
% 両方パスに入れたなど)、MATLAB はパスで先にある方の +slc を、開いている両方のアプリで使う (後から開いたアプリの SlideCore が
% 先になり、先に開いていたアプリもそれを使う)。版が足りなければ止め、版の違う SlideCore が並んでいれば知らせる
% (前は版が足りなくても警告だけ)
[used, v, others] = coreOnPath();
msg = "";
if ~isempty(others)                                   % パス (Windows の \ など) は書式に入れない
    msg = "パスに SlideCore が " + (numel(others) + 1) + " つあります。使われるのはパスで先にある " + v + " (" + used + ") です。ほかは:" + ...
        join(newline + "  " + [others.version] + " (" + [others.folder] + ")", "");
end
if ~isempty(v) && versionLess(v, minCore)
    error("vs:oldSlideCore", "%s", "VoicedSlide " + vs.version() + " には SlideCore " + minCore + " 以上が要りますが、使われるのは " + v + ...
        " (" + used + ") です。" + newline + msg + newline + "新しい VoicedSlide (同梱の SlideCore ごと) に入れ替えるか、古い方 " + ...
        "(ツールボックスならアドオン マネージャーで古い版をアンインストール、フォルダなら rmpath) をパスから外してから、MATLAB を開き直してください。");
elseif ~isempty(others) && any([others.version] ~= v)
    warning("vs:multipleSlideCore", "%s", msg + newline + "版がそろっていないと、もう一方のアプリが動かないことがあります。" + ...
        "同じ版の SlideCore を同梱した VoicedSlide・AnimatedSlide に入れ替えてください。");
end
if ~opts.Quiet
    fprintf("VoicedSlide %s / SlideCore %s (%s)\n", vs.version(), slc.version(), fileparts(which("slc.version")));
end
end

function [used, v, others] = coreOnPath()
% パスに乗っている SlideCore (+slc/version.m のあるフォルダ) を順に調べる。which は同じ名前の部品を 1 つしか返さないので、
% パスのフォルダを順に見る。used = 使われる方 (先の方) のフォルダ、v = その版、others = 残り (folder, version)
p = string(strsplit(path, pathsep));
p = p(~startsWith(p, matlabroot));           % MATLAB 本体のフォルダ (約 2000 か所) は見ない。SlideCore はそこに入らない
                                             % (全部を isfile で見ると、Windows の ARM の上で 3〜6 秒かかった。2026-10-27)
f = p(arrayfun(@(x) isfile(fullfile(x, "+slc", "version.m")), p));
used = ""; v = ""; others = struct("folder", {}, "version", {});
for i = 1:numel(f)
    t = regexp(fileread(fullfile(f(i), "+slc", "version.m")), 'v\s*=\s*"(\d+\.\d+\.\d+)', "tokens", "once");
    if isempty(t), ver = "?"; else, ver = string(t{1}); end
    if i == 1, used = f(i); v = ver; else, others(end+1) = struct("folder", f(i), "version", ver); end %#ok<AGROW>
end
if isempty(f), v = string(regexp(slc.version(), '^\d+\.\d+\.\d+', "match", "once")); used = fileparts(fileparts(which("slc.version"))); end
end

function tf = versionLess(a, b)
pa = str2double(split(a, ".")); pb = str2double(split(b, "."));
tf = false;
for i = 1:min(numel(pa), numel(pb))
    if pa(i) < pb(i), tf = true; return; elseif pa(i) > pb(i), return; end
end
end
