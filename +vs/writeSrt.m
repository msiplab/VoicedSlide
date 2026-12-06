function nMissing = writeSrt(f, clips, maxChars, lang)
% WRITESRT  字幕を SRT で書き出す。発話区間を字幕ごとの文字数比で配分する
%
%   vs.writeSrt("out/presentation.srt", clips)              % 音声の言語 (clips.text)
%   vs.writeSrt("out/presentation_en.srt", clips, 80, "en") % 英語 (clips.texts.en)
%   nMissing = vs.writeSrt(...)   % 発話があるのにその言語のセリフがないスライドの数
%
%   音声と違う言語の字幕も、そのスライドの発話区間に文字数の比で割り当てる。

arguments
    f, clips
    maxChars double = 40
    lang string = ""
end

fid = fopen(f, "w", "n", "UTF-8");
if fid < 0, error(vs.tr("ファイルを書き込めません: %s"), f); end
c = onCleanup(@() fclose(fid));
n = 0; nMissing = 0;
for k = 1:numel(clips)
    if isempty(clips(k).speech), continue; end
    if lang == ""
        t = clips(k).text; splitLang = "ja";
    else
        t = clips(k).texts.(lang); splitLang = lang;
    end
    if strlength(t) == 0, nMissing = nMissing + 1; continue; end
    parts = vs.splitSubtitle(t, maxChars, splitLang);
    if isempty(parts), continue; end
    w = strlength(parts) / sum(strlength(parts));
    t0 = clips(k).speech(1); T = diff(clips(k).speech);
    for p = 1:numel(parts)
        n = n + 1; t1 = t0 + w(p) * T;
        fprintf(fid, "%d\n%s --> %s\n%s\n\n", n, vs.srtTime(t0), vs.srtTime(t1), parts(p));
        t0 = t1;
    end
end
end
