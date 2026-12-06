function dest = publishToMatlabDrive(dest, opts)
% PUBLISHTOMATLABDRIVE  利用者に必要なファイルだけを MATLAB Drive のフォルダへコピーする
%
%   tools/publishToMatlabDrive                                  % 既定: <ホーム>\MATLAB Drive\voicedslide (Linux・macOS は ~/MATLAB-Drive/voicedslide)
%   tools/publishToMatlabDrive("C:\Users\me\MATLAB Drive\VoicedSlide")
%   publishToMatlabDrive(tmp, Media=false)                      % 動画を除く (tools/buildApp・buildToolbox が使う)
%
%   コピーするもの: VoicedSlideApp.m, vsSetup.m, +vs/, samples/, templates/ (ひな形の tex・md・latexmkrc), tests/, resources/, MANUAL.md, README.md, CHANGELOG.md,
%                   SlideCore/ (共通の部品 +slc・latex (s2vnarration.sty)・tools・resources を同梱。vsSetup が見つける)、
%                   LICENSE (MIT。配るときにも付ける)、
%                   入門の PDF と動画 (VoicedSlide入門.pdf / .mp4。最初に見るのでコピー先の直下に)、
%                   英語版の Introduction to VoicedSlide.pdf / .mp4 (voicedslide-tutorial-en.tex。並べて置く。1.6.0)、
%                   入門・Introduction の 1 ファイルの HTML (.html。ブラウザで開く。1.12.0)、
%                   ユーザーマニュアルの PDF (VoicedSlideユーザーマニュアル.pdf。直下に。1.14.1 までは docs/) (あれば)
%   コピーしないもの: tools/ (学習のスクリプトを除く)・docs の組版用ファイル・.git など、上に挙げていないもの
%
%   +vs/・tests/・samples/・SlideCore/ はコピー先で作り直す (消えたファイルが残らないように)。
%   コピー先の直下にある利用者のファイル (PDF・セリフ・出力フォルダなど) には触れない。
%   前の版の名前・置き場所のファイル (Slide2VideoApp.m・docs/Slide2Video入門.*・docs/VoicedSlide入門.*・
%   docs/VoicedSlideユーザーマニュアル.pdf・+s2v/ (1.15.0 で +vs に改名)) は消す
%   (残ると古いアプリが新しい +vs と組み合わさる。1.2.0 で VoicedSlide に改名)。
%   共有するときは、MATLAB Drive Online でこのフォルダを「閲覧のみ」で共有し、
%   利用者には自分の MATLAB Drive へコピーして使ってもらう (次の更新で上書きされるため)。
%   1.3.0 までの共有フォルダ slide2video は、そのまま残して更新しない。

arguments
    dest string = defaultDest()                   % 1.3.0 から voicedslide (前は slide2video)
    opts.Media logical = true                     % 入門の動画も写す (大きい)。tools/buildApp・buildToolbox は false
end

root = fileparts(fileparts(mfilename("fullpath")));
if ~isfolder(dest), mkdir(dest); end

old = ["Slide2VideoApp.m", fullfile("docs", "Slide2Video入門.pdf"), fullfile("docs", "Slide2Video入門.mp4"), ...   % 前の版の名前
    fullfile("docs", "VoicedSlide入門.pdf"), fullfile("docs", "VoicedSlide入門.mp4"), ...                            % 前の置き場所 (今は直下)
    fullfile("docs", "VoicedSlideユーザーマニュアル.pdf")];   % 1.15.0 から直下 (AnimatedSlide の共有フォルダとそろえる)
for f = old
    if isfile(fullfile(dest, f))
        delete(fullfile(dest, f));
        fprintf("前の版のファイルを消しました: %s\n", f);
    end
end
if isfolder(fullfile(dest, "docs")) && isempty(setdiff({dir(fullfile(dest, "docs")).name}, {'.', '..', '.MATLABDriveTag'}))
    rmdir(fullfile(dest, "docs"), "s");                     % 空になった docs/
end
if isfolder(fullfile(dest, "+s2v")), rmdir(fullfile(dest, "+s2v"), "s"); end   % 1.15.0 で +vs に改名 (残ると古い関数が並ぶ)

for d = ["+vs", "samples", "tests", "resources", "latex"]       % latex/ は 1.4.0 から SlideCore に (前の版の残りを消す)
    target = fullfile(dest, d);
    if isfolder(target), rmdir(target, "s"); end
    if isfolder(fullfile(root, d)), copyfile(fullfile(root, d), target); end
end
% templates/ (ひな形) は tex・md・latexmkrc だけ (組版の途中のファイルや PDF は写さない)
target = fullfile(dest, "templates"); if isfolder(target), rmdir(target, "s"); end; mkdir(target);
for f = [dir(fullfile(root, "templates", "*.tex")); dir(fullfile(root, "templates", "*.md")); dir(fullfile(root, "templates", "latexmkrc"))]'
    copyfile(fullfile(f.folder, f.name), fullfile(target, f.name));
end
vsSetup(Quiet=true);
core = fileparts(fileparts(which("slc.version")));             % SlideCore を同梱 (利用者はフォルダ 1 つで使える)
target = fullfile(dest, "SlideCore");
if isfolder(target), rmdir(target, "s"); end
mkdir(target);
for d = ["+slc", "latex", "tools", "resources"]
    copyfile(fullfile(core, d), fullfile(target, d));
end
for f = ["README.md", "CHANGELOG.md", "LICENSE"]
    if isfile(fullfile(core, f)), copyfile(fullfile(core, f), fullfile(target, f)); end
end
target = fullfile(dest, "tools"); if isfolder(target), rmdir(target, "s"); end; mkdir(target);
for f = ["sbv2_train.py", "sovits_train.py"]                   % 画面とマニュアルが案内する学習のスクリプト (読み上げの *_tts.py は SlideCore)
    if isfile(fullfile(root, "tools", f)), copyfile(fullfile(root, "tools", f), fullfile(target, f)); end
end
for f = ["VoicedSlideApp.m", "vsSetup.m", "MANUAL.md", "README.md", "CHANGELOG.md", "LICENSE"]
    copyfile(fullfile(root, f), fullfile(dest, f));
end

% 初心者向けマニュアル (beamer) の PDF と動画は直下に (最初に見るもの)。ユーザーマニュアル (A4) の PDF も直下に
% (1.15.0。AnimatedSlide の共有フォルダ・slidetools とそろえる)
tut = fullfile(root, "docs", "tutorial");
items = [fullfile(tut, "voicedslide-tutorial.pdf"), fullfile(tut, "voicedslide-tutorial_out", "presentation.mp4"), ...
    fullfile(root, "docs", "manual", "voicedslide-manual.pdf"), ...
    fullfile(tut, "voicedslide-tutorial-en.pdf"), fullfile(tut, "voicedslide-tutorial-en_out", "presentation.mp4"), ...   % 英語版 (並べて置く)
    fullfile(tut, "voicedslide-tutorial_out", "presentation.html"), fullfile(tut, "voicedslide-tutorial-en_out", "presentation.html")];   % 1 ファイルの HTML (1.12.0)
names = ["VoicedSlide入門.pdf", "VoicedSlide入門.mp4", "VoicedSlideユーザーマニュアル.pdf", ...
    "Introduction to VoicedSlide.pdf", "Introduction to VoicedSlide.mp4", "VoicedSlide入門.html", "Introduction to VoicedSlide.html"];
if ~opts.Media, items([2 5 6 7]) = []; names([2 5 6 7]) = []; end   % 動画と HTML を除く
for i = 1:numel(items)
    if isfile(items(i))
        target = fullfile(dest, names(i));
        if ~isfolder(fileparts(target)), mkdir(fileparts(target)); end
        copyfile(items(i), target);
    end
end

d = dir(fullfile(dest, "**", "*"));
d = d(~[d.isdir]);
fprintf("%d 個のファイルを %s にコピーしました。\n", numel(d), dest);
end

function d = defaultDest()
% MATLAB Drive の voicedslide。Windows は <ホーム>\MATLAB Drive、Linux・macOS は ~/MATLAB-Drive
name = string(slc.addonSetting("VoicedSlide", "driveFolder", "voicedslide"));   % 名前はアドオンの settings.json で変えられる
if ispc
    d = fullfile(getenv("USERPROFILE"), "MATLAB Drive", name);
else
    d = fullfile(getenv("HOME"), "MATLAB-Drive", name);
end
d = string(d);
end
