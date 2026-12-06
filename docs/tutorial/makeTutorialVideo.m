function makeTutorialVideo(opts)
% MAKETUTORIALVIDEO  初心者向けマニュアル (voicedslide-tutorial.pdf) を動画にする
%
%   makeTutorialVideo                 % 日本語の声 (voicedslide-tutorial_project.json)
%   makeTutorialVideo(Lang="en")      % 英語版 (voicedslide-tutorial-en.tex と -en_project.json。声は Kokoro。出力は voicedslide-tutorial-en_out/)
%
%   tex (voicedslide-tutorial.tex) を組版し、各フレームの \narration に書いたセリフ (PDF に埋め込まれる) で動画にする。
%   設定は voicedslide-tutorial_project.json にある (音声合成エンジン・声・字幕の言語・合成音声の印・読み替え辞書など)。
%   値を変えるときは、アプリで voicedslide-tutorial.tex を開き、設定タブで変えて［プロジェクト保存…］する
%   (このスクリプトには値を書かない)。辞書などの相対パスは JSON の場所から解決される。
%   出力は voicedslide-tutorial_out/ (presentation.mp4 / .xml / _ja.srt / _en.srt)。

arguments
    opts.Lang string = "ja"
end
here = string(fileparts(mfilename("fullpath")));
suffix = ""; if opts.Lang ~= "ja", suffix = "-" + opts.Lang; end      % 言語ごとの TeX・設定・出力先 (値は JSON。アプリで TeX を開くと同じ JSON が読まれる)
proj = fullfile(here, "voicedslide-tutorial" + suffix + "_project.json");
if ~isfile(proj)
    error("vs:noProject", "設定がありません: %s (アプリで voicedslide-tutorial.tex を開き、［プロジェクト保存…］で作ってください)", proj);
end
cfg = vs.loadProject(proj);
cfg.texFile    = fullfile(here, "voicedslide-tutorial" + suffix + ".tex");      % 置き場所で決まるものだけここで
cfg.scriptFile = "";                                               % セリフは tex から
cfg.outDir     = fullfile(here, "voicedslide-tutorial" + suffix + "_out");

tic
cfg.pdfFile = slc.compileTex(cfg.texFile);
imgs = slc.pdfToImages(cfg.pdfFile, fullfile(cfg.outDir, "slides"), cfg);
[S, ~, found] = slc.readPdfNarration(cfg.pdfFile, numel(imgs), slc.popplerTool(cfg, "pdfdetach"));
if ~found, error("PDF にセリフが埋め込まれていません: %s", cfg.pdfFile); end
D = slc.readDict(cfg.dictFile);
[clips, msgs] = vs.makeTimeline(S, imgs, cfg, D, @(k, n) fprintf("音声 %d / %d\n", k, n));
fprintf("注意: %s\n", msgs);
[files, msgs] = vs.writeOutputs(clips, cfg, "all", @(k, n) fprintf("動画 %d / %d (%.0f 秒)\n", k, n, toc));
fprintf("注意: %s\n", msgs);
fprintf("出力: %s\n", files);
fprintf("完了: %.1f 秒の動画 (処理 %.0f 秒)\n", (clips(end).start + clips(end).dur) / cfg.fps, toc);
end
