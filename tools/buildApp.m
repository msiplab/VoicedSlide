function outDir = buildApp(outDir, opts)
% BUILDAPP  VoicedSlide のアプリ全体を MATLAB Compiler で単独アプリにする (MATLAB を持たない人向け)
%
%   addpath tools; buildApp                  % dist/app-<win64|glnxa64>/ に作る (インストーラーも)
%   buildApp(outDir, Installer=false)        % exe だけ (試すとき。数分速い)
%
%   できるもの (outDir の中):
%     installer/  … VoicedSlideInstaller (MATLAB Runtime をネットから入れてアプリを入れる。利用者にはこれを渡す)
%     app/        … VoicedSlide.exe (Linux は VoicedSlide と run_VoicedSlide.sh)。Runtime を入れてある PC ならこれだけで動く
%     templates/、VoicedSlideユーザーマニュアル.pdf、VoicedSlide入門.pdf、はじめに.txt
%   MATLAB Compiler はその OS のものしか作れないので、Windows 版は Windows で、Linux 版は Linux で作る。
%   単独アプリは公開していない。配る人が、自分の共有フォルダ (MATLAB Drive の slidetools/windows/VoicedSlide/ など。
%   Linux は linux/VoicedSlide/) に置く。
%   中身は publishToMatlabDrive(…, Media=false) の写し (SlideCore も) を一時フォルダに作ってから固める
%   (何を入れるかは publishToMatlabDrive の 1 か所で決める)。
%   単独アプリでできないこと: MATLAB の Whisper (speechClient)。聞き取りは whisper.cpp を使う。
%   外部のツール (Poppler・ffmpeg・whisper.cpp・Ollama・TeX・PowerPoint) は MATLAB 版と同じく、その PC に入れたものを呼ぶ。

arguments
    outDir string = ""
    opts.Installer logical = true
end
root = fileparts(fileparts(mfilename("fullpath")));
if strlength(outDir) == 0, outDir = fullfile(root, "dist", "app-" + computer("arch")); end
if isempty(ver("compiler")) || ~license("test", "Compiler"), error("MATLAB Compiler (製品とライセンス) がありません。アドオン エクスプローラーで入れてください。"); end
run(fullfile(root, "vsSetup.m"));
appVer = regexprep(extractBefore(vs.version(), " "), '[^\d\.]', '');

% --- 写しを作る (SlideCore も同梱)。依存の解析が写しの方を見るよう、パスの先頭に置く ---
stage = fullfile(tempdir, "vs-app-stage");
if isfolder(stage), rmdir(stage, "s"); end
publishToMatlabDrive(stage, Media=false);
copyfile(fullfile(root, "tools", "vsAppMain.m"), fullfile(stage, "vsAppMain.m"));
oldPath = path; restore = onCleanup(@() path(oldPath));
addpath(stage, fullfile(stage, "SlideCore"));

% データのファイルは依存の解析で見つからないので渡す (単独アプリの中では vs.appRoot / slc.coreRoot が探す)
add = ["resources", "tools", "MANUAL.md", "LICENSE", fullfile("+vs", "micVolume.ps1"), ...
       fullfile("SlideCore", ["latex", "tools", "resources", "LICENSE"]), fullfile("SlideCore", "+slc", "winrtTts.ps1")];
add = fullfile(stage, add);
add = add(isfolder(add) | isfile(add));
if isfolder(fullfile(outDir, "app")), rmdir(fullfile(outDir, "app"), "s"); end
o = compiler.build.StandaloneApplicationOptions(fullfile(stage, "vsAppMain.m"), ...
    ExecutableName="VoicedSlide", ExecutableVersion=appVer, ...
    ExecutableIcon=fullfile(stage, "resources", "logomsiplab.png"), ...
    OutputDir=fullfile(outDir, "app"), AdditionalFiles=add, ...
    AutoDetectDataFiles=true, TreatInputsAsNumeric=false, Verbose="off");
fprintf("MATLAB Compiler で組み立てています (数分かかります): %s\n", outDir);
if ispc
    % Windows はコンソールの窓を出さない形にし、MATLAB Runtime が立ち上がるまで起動画面を出す
    % (起動に時間がかかるため。その後はアプリの窓の slc.startCover)
    o.ExecutableSplashScreen = slc.splashImage(fullfile(stage, "splash.png"), App="VoicedSlide", Version=appVer, ...
        Logo=fullfile(stage, "resources", "logomsiplab.png"));
    results = compiler.build.standaloneWindowsApplication(o);
else
    results = compiler.build.standaloneApplication(o);
end

% --- 横に置くもの (利用者が開く・写す) ---
copyfile(fullfile(stage, "templates"), fullfile(outDir, "templates"));
for f = ["VoicedSlide入門.pdf", "Introduction to VoicedSlide.pdf", "VoicedSlideユーザーマニュアル.pdf", "LICENSE"]   % 英語版の入門も (1.6.0)
    [~, nm, ext] = fileparts(f);
    if isfile(fullfile(stage, f)), copyfile(fullfile(stage, f), fullfile(outDir, nm + ext)); end
end
writeReadme(fullfile(outDir, "はじめに.txt"), appVer);

if opts.Installer
    p = compiler.package.InstallerOptions(results, ...
        InstallerName="VoicedSlideInstaller", ApplicationName="VoicedSlide", Version=appVer, ...
        AuthorName="Shogo MURAMATSU", AuthorCompany="MSIP Lab, Niigata University", ...
        Summary="PDF のスライドとセリフから、合成音声とレーザーポインタの付いた講義動画を作る", ...
        InstallerIcon=fullfile(stage, "resources", "logomsiplab.png"), ...
        RuntimeDelivery="web", OutputDir=fullfile(outDir, "installer"));
    fprintf("インストーラーを作っています: %s\n", p.OutputDir);
    compiler.package.installer(results, Options=p);
end
fprintf("できました: %s\n", outDir);
end

function writeReadme(file, appVer)
% 共有フォルダのリンク: アドオンの settings.json の {"VoicedSlide": {"shareLink": "…"}} (slc.addonSetting)。
% なければ MATLAB の設定 setpref("VoicedSlide", "shareLink", "…")。どちらもなければ書かない (公開のリポジトリに入れない)
link = string(slc.addonSetting("VoicedSlide", "shareLink", string(getpref("VoicedSlide", "shareLink", ""))));
tools = string(slc.addonSetting("VoicedSlide", "toolsFolder", "slidetools"));   % 配る共有フォルダの名前 (アドオンの settings.json。無ければ仮の名前)
if strlength(link) > 0, share = "共有リンク: " + link; else, share = "(共有フォルダの場所は、配った人に聞いてください)"; end
t = [
"VoicedSlide " + appVer + " (単独アプリ / standalone application)"
""
"MATLAB を持っていない人のための形です。MATLAB を持っている人は、ツールボックス VoicedSlide-<版>.mltbx を使ってください"
"(https://github.com/msiplab/VoicedSlide/releases か、共有フォルダ " + tools + " の toolbox/)。"
share
""
"■ 入れ方"
"  installer/ の VoicedSlideInstaller を実行します。MATLAB Runtime (無料) もネットから入ります。"
"  (Runtime がすでにある PC では、app/ の VoicedSlide をそのまま実行できます)"
""
"■ 使い方"
"  VoicedSlide入門.pdf と VoicedSlideユーザーマニュアル.pdf (「入れ方」の節) を見てください。"
"  templates/ に、PDF に添えるセリフと beamer のひな形があります。"
"  Poppler (pdftoppm) と ffmpeg が要ります。声・聞き取りは MATLAB 版と同じく、その PC に入れたツールを使います。"
""
"■ 単独アプリでできないこと"
"  MATLAB の Whisper (speechClient)。聞き取りは whisper.cpp を使います。"
""
"--- English ---"
"For users without MATLAB. Run installer/VoicedSlideInstaller (it downloads the free MATLAB Runtime)."
"See the user manual (section ""入れ方""). Poppler (pdftoppm) and ffmpeg are required."
"MATLAB Whisper (speechClient) is not available in the standalone application; whisper.cpp is used."
];
writelines(t, file, Encoding="UTF-8");
end
