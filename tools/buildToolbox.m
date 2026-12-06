function file = buildToolbox(outDir)
% BUILDTOOLBOX  VoicedSlide を MATLAB のツールボックス (.mltbx) にする (MATLAB を持っている人向け)
%
%   addpath tools; buildToolbox            % dist/VoicedSlide-<版>.mltbx
%   buildToolbox(outDir)
%
%   中身は publishToMatlabDrive(…, Media=false) の写し (SlideCore も同梱。入門とマニュアルの PDF も)。
%   利用者は .mltbx をダブルクリックで入れ (MATLAB の［アドオン］→［アドオンの管理］で版の確認・更新・削除)、
%   コマンド ウィンドウで VoicedSlideApp と打つ。パスはインストールが足す (このフォルダと SlideCore/)。
%   識別子 (下の id) は変えない: 同じ id の新しい版を入れると、MATLAB が前の版を置き換える。
%   git には入れず、GitHub の Releases (https://github.com/msiplab/VoicedSlide/releases) に置く。
%   配る人は、自分の共有フォルダ (MATLAB Drive の slidetools/toolbox/ など。アプリの共有フォルダとは別) にも置ける。

arguments
    outDir string = ""
end
id = "efdde6bb-e3b9-43a8-9808-02f598dcc308";          % VoicedSlide のツールボックスの識別子 (固定)
root = fileparts(fileparts(mfilename("fullpath")));
if strlength(outDir) == 0, outDir = fullfile(root, "dist"); end
if ~isfolder(outDir), mkdir(outDir); end
run(fullfile(root, "vsSetup.m"));
appVer = regexprep(extractBefore(vs.version(), " "), '[^\d\.]', '');

stage = fullfile(tempdir, "VoicedSlide");             % フォルダの名前がインストール先の名前になる
if isfolder(stage), rmdir(stage, "s"); end
publishToMatlabDrive(stage, Media=false);

o = matlab.addons.toolbox.ToolboxOptions(stage, id, ...
    ToolboxName="VoicedSlide", ToolboxVersion=appVer, ...
    Summary="PDF のスライドとセリフから、合成音声とレーザーポインタの付いた講義動画を作る (MSIP Lab)", ...
    AuthorName="Shogo MURAMATSU", AuthorCompany="MSIP Lab, Niigata University", ...
    ToolboxImageFile=fullfile(stage, "resources", "logomsiplab.png"), ...
    ToolboxMatlabPath=[string(stage), fullfile(stage, "SlideCore")], ...
    OutputFile=fullfile(outDir, "VoicedSlide-" + appVer + ".mltbx"));
o.Description = "使い方: コマンド ウィンドウで VoicedSlideApp。入門の PDF とユーザーマニュアル (PDF) はインストール先のフォルダにあります " + ...
    "(MATLAB の［アドオン］→［アドオンの管理］→ VoicedSlide の［…］→［フォルダーを開く］)。" + ...
    "Poppler (pdftoppm)・ffmpeg と Text Analytics Toolbox (pdfinfo) が要ります。";
matlab.addons.toolbox.packageToolbox(o);
file = o.OutputFile;
d = dir(file);
fprintf("できました: %s (%.1f MB)\n", file, d.bytes / 1e6);
end
